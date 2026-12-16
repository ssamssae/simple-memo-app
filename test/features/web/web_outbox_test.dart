import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:simple_memo_app/features/web/services/web_memo_store.dart';
import 'package:simple_memo_app/models/memo.dart';

/// T-261215-176 웹 저장 길 하나. VM 에서 돈다.
/// R2 읽기 실패 중 글 유지 · R3 합치기 · R4 다시 보내기 · R5 답 다섯 가지 · R6 · R7.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const openedAt = '2026-12-15T01:00:00.000Z';

  Map<String, dynamic> row(
    String id,
    String content,
    double sort, {
    String at = openedAt,
    bool favorite = false,
    String? deletedAt,
  }) {
    return {
      'memo': {
        'id': id,
        'content': content,
        'isFavorite': favorite,
        'createdAt': '2026-12-15T00:00:00.000Z',
        'updatedAt': at,
        'deletedAt': ?deletedAt,
      },
      'sortIndex': sort,
    };
  }

  http.Response jsonResponse(Object body, int status) {
    return http.Response(
      jsonEncode(body),
      status,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );
  }

  test('R2. 읽기가 실패해도 글이 남고 복구 뒤 나간다', () async {
    final rows = {'a': row('a', '원본', 1)};
    var offline = false;
    var failGet = false;
    final puts = <String>[];
    final store = WebMemoStore(
      origin: Uri.parse('http://memo.test'),
      client: MockClient((request) async {
        if (request.method == 'GET') {
          if (failGet) throw http.ClientException('offline');
          return jsonResponse({'memos': rows.values.toList()}, 200);
        }
        if (offline) throw http.ClientException('offline');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final memo = Map<String, dynamic>.from(body['memo'] as Map);
        puts.add('${memo['id']} ${memo['content']}');
        rows[memo['id'] as String] = {
          'memo': memo,
          'sortIndex': body['sortIndex'],
        };
        return jsonResponse(rows[memo['id']]!, 200);
      }),
    );
    final opened = (await store.loadMemos()).single;
    offline = true;
    final edited = opened.copyWith(
      content: '남길 글',
      updatedAt: DateTime.utc(2026, 12, 15, 3),
    );
    expect(await store.saveChanges(changed: [edited]), isFalse);
    expect(store.visible.single.content, '남길 글');
    failGet = true;
    expect((await store.loadMemos()).single.content, '남길 글');
    expect(puts, isEmpty);
    failGet = false;
    offline = false;
    expect((await store.loadMemos()).single.content, '남길 글');
    expect(puts, ['a 남길 글']);
    expect((rows['a']!['memo'] as Map)['content'], '남길 글');
  });

  test('R3. 글 변경 위에 삭제를 얹고, 취소하면 변경을 지운다', () async {
    final rows = {
      'a': row('a', '원본', 1),
      'b': row('b', '둘째', 2),
    };
    var offline = true;
    final puts = <Map<String, dynamic>>[];
    final store = WebMemoStore(
      origin: Uri.parse('http://memo.test'),
      client: MockClient((request) async {
        if (request.method == 'GET') {
          return jsonResponse({'memos': rows.values.toList()}, 200);
        }
        if (offline) throw http.ClientException('offline');
        final id = request.url.pathSegments.last;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        puts.add({'id': id, ...body});
        final memo = Map<String, dynamic>.from(body['memo'] as Map);
        final stored = rows[id];
        final storedAt = stored == null
            ? null
            : (stored['memo'] as Map)['updatedAt'];
        final base = body['baseUpdatedAt'];
        final ok = base == null ? stored == null : storedAt == base;
        if (!ok) {
          return jsonResponse(stored ?? {'error': 'conflict'}, 409);
        }
        rows[id] = {'memo': memo, 'sortIndex': body['sortIndex']};
        return jsonResponse(rows[id]!, 200);
      }),
    );
    final opened = await store.loadMemos();
    final edited = opened
        .singleWhere((memo) => memo.id == 'a')
        .copyWith(content: '원본 더', updatedAt: DateTime.utc(2026, 12, 15, 3));
    expect(await store.saveChanges(changed: [edited]), isFalse);
    offline = false;
    final deleted = edited.copyWith(deletedAt: DateTime.utc(2026, 12, 16));
    expect(
      await store.saveChanges(changed: [deleted], flagsOnly: true),
      isTrue,
    );
    final saved = (rows['a']!['memo'] as Map);
    expect(saved['content'], '원본 더');
    expect(saved['deletedAt'], isNotNull);

    puts.clear();
    final fresh = {
      'a': row('a', '원본', 1),
      'b': row('b', '둘째', 2),
    };
    rows
      ..clear()
      ..addAll(fresh);
    final bg = WebMemoStore(
      origin: Uri.parse('http://memo.test'),
      client: MockClient((request) async {
        if (request.method == 'GET') {
          return jsonResponse({'memos': fresh.values.toList()}, 200);
        }
        if (fresh['a']!['memo']['content'] == '원본' &&
            request.url.pathSegments.last == 'a') {
          throw http.ClientException('offline');
        }
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        puts.add(body);
        final memo = Map<String, dynamic>.from(body['memo'] as Map);
        fresh[memo['id'] as String] = {
          'memo': memo,
          'sortIndex': body['sortIndex'],
        };
        return jsonResponse(fresh[memo['id']]!, 200);
      }),
    );
    final base = await bg.loadMemos();
    final mine = base.singleWhere((memo) => memo.id == 'a');
    expect(
      await bg.saveChanges(
        changed: [
          mine.copyWith(
            content: '원본 더',
            updatedAt: DateTime.utc(2026, 12, 15, 3),
          ),
        ],
      ),
      isFalse,
    );
    expect(await bg.saveChanges(changed: [mine]), isTrue);
    fresh['a'] = row('a', '다른 기기 글', 1, at: '2026-12-15T02:00:00.000Z');
    final shown = await bg.loadMemos();
    expect(shown.singleWhere((memo) => memo.id == 'a').content, '다른 기기 글');
    expect(
      shown.any((memo) => memo.content.contains(WebMemoStore.conflictMarker)),
      isFalse,
    );
  });

  test('R4. 같은 글의 저장과 두 번째 읽기가 안 간 변경을 다시 보낸다', () async {
    final rows = {'a': row('a', '원본', 1)};
    var offline = true;
    final puts = <String>[];
    final store = WebMemoStore(
      origin: Uri.parse('http://memo.test'),
      client: MockClient((request) async {
        if (request.method == 'GET') {
          return jsonResponse({'memos': rows.values.toList()}, 200);
        }
        if (offline) throw http.ClientException('offline');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final memo = Map<String, dynamic>.from(body['memo'] as Map);
        puts.add(memo['content'] as String);
        rows['a'] = {'memo': memo, 'sortIndex': body['sortIndex']};
        return jsonResponse(rows['a']!, 200);
      }),
    );
    final opened = (await store.loadMemos()).single;
    final edited = opened.copyWith(
      content: '원본 길게 쓴 글',
      updatedAt: DateTime.utc(2026, 12, 15, 3),
    );
    expect(await store.saveChanges(changed: [edited]), isFalse);
    offline = false;
    expect(await store.saveChanges(changed: [edited]), isTrue);
    expect(puts, ['원본 길게 쓴 글']);

    puts.clear();
    offline = true;
    final more = edited.copyWith(
      content: '한 번 더',
      updatedAt: DateTime.utc(2026, 12, 15, 4),
    );
    expect(await store.saveChanges(changed: [more]), isFalse);
    offline = false;
    expect((await store.loadMemos()).single.content, '한 번 더');
    expect(puts, ['한 번 더']);
  });

  test('R5. 200·409·없는 409·400·연결 끊김을 각자 다룬다', () async {
    final notices = <WebNoticeKind>[];
    final rows = <String, Map<String, dynamic>>{
      'a': row('a', '원본', 1),
      'b': row('b', '둘째', 2),
    };
    String mode = 'ok';
    final log = <String>[];
    final store = WebMemoStore(
      origin: Uri.parse('http://memo.test'),
      hooks: WebMemoHooks(notice: notices.add),
      client: MockClient((request) async {
        if (request.method == 'GET') {
          return jsonResponse({'memos': rows.values.toList()}, 200);
        }
        final id = request.url.pathSegments.last;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final memo = Map<String, dynamic>.from(body['memo'] as Map);
        log.add('$mode $id ${memo['content']}');
        if (mode == 'stop' && id == 'a') throw http.ClientException('offline');
        if (mode == 'bad' && id == 'a') return jsonResponse({'error': 'bad'}, 400);
        if (mode == 'gone' && id == 'a') {
          return jsonResponse({'error': 'conflict'}, 409);
        }
        if (mode == 'clash' && id == 'a') {
          final server = Map<String, dynamic>.from(rows['a']!['memo'] as Map);
          server['content'] = '다른 기기 글';
          server['updatedAt'] = '2026-12-15T02:00:00.000Z';
          rows['a'] = {'memo': server, 'sortIndex': 1};
          return jsonResponse(rows['a']!, 409);
        }
        if (rows[id] == null && body['baseUpdatedAt'] != null) {
          return jsonResponse({'error': 'conflict'}, 409);
        }
        rows[id] = {'memo': memo, 'sortIndex': body['sortIndex']};
        return jsonResponse(rows[id]!, 200);
      }),
    );
    final opened = await store.loadMemos();
    Memo memo(String id) => opened.singleWhere((item) => item.id == id);

    mode = 'ok';
    expect(
      await store.saveChanges(
        changed: [
          memo('a').copyWith(
            content: '저장됨',
            updatedAt: DateTime.utc(2026, 12, 15, 3),
          ),
        ],
      ),
      isTrue,
    );
    expect((rows['a']!['memo'] as Map)['content'], '저장됨');

    mode = 'bad';
    log.clear();
    final before = notices.length;
    expect(
      await store.saveMemos([
        memo('a').copyWith(
          content: '거절된 글',
          updatedAt: DateTime.utc(2026, 12, 15, 6),
        ),
        memo('b').copyWith(
          content: '둘째는 간다',
          updatedAt: DateTime.utc(2026, 12, 15, 6),
        ),
      ]),
      isFalse,
    );
    expect(log.any((line) => line.contains('b 둘째는 간다')), isTrue);
    expect(store.visible.any((item) => item.content == '거절된 글'), isTrue);
    expect(
      notices.skip(before).contains(WebNoticeKind.saveFailed),
      isTrue,
    );

    mode = 'stop';
    log.clear();
    final stopped = await store.saveMemos([
      memo('a').copyWith(
        content: '끊긴 글',
        updatedAt: DateTime.utc(2026, 12, 15, 7),
      ),
      memo('b').copyWith(
        content: '가면 안 됨',
        updatedAt: DateTime.utc(2026, 12, 15, 7),
      ),
    ]);
    expect(stopped, isFalse);
    expect(log.any((line) => line.contains('가면 안 됨')), isFalse);
    expect(store.visible.any((item) => item.content == '끊긴 글'), isTrue);

    mode = 'clash';
    expect(
      await store.saveChanges(
        changed: [
          memo('a').copyWith(
            content: '내 글',
            updatedAt: DateTime.utc(2026, 12, 15, 4),
          ),
        ],
      ),
      isTrue,
    );
    expect((rows['a']!['memo'] as Map)['content'], '다른 기기 글');
    expect(
      rows.values.any((entry) {
        final text = (entry['memo'] as Map)['content'] as String;
        return text.contains('내 글') && text.contains(WebMemoStore.conflictMarker);
      }),
      isTrue,
    );
  });

  test('R5 AF. 없는 메모의 표시 변경은 버리고 다음 메모는 보낸다', () async {
    final rows = {
      'a': row('a', '원본', 1),
      'b': row('b', '둘째', 2),
    };
    final log = <String>[];
    final store = WebMemoStore(
      origin: Uri.parse('http://memo.test'),
      client: MockClient((request) async {
        if (request.method == 'GET') {
          return jsonResponse({'memos': rows.values.toList()}, 200);
        }
        final id = request.url.pathSegments.last;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final memo = Map<String, dynamic>.from(body['memo'] as Map);
        log.add('$id ${memo['content']}');
        if (!rows.containsKey(id)) {
          return jsonResponse({'error': 'conflict'}, 409);
        }
        final storedAt = (rows[id]!['memo'] as Map)['updatedAt'];
        if (body['baseUpdatedAt'] != storedAt) {
          return jsonResponse({'error': 'conflict'}, 409);
        }
        rows[id] = {'memo': memo, 'sortIndex': body['sortIndex']};
        return jsonResponse(rows[id]!, 200);
      }),
    );
    final opened = await store.loadMemos();
    rows.remove('a');
    expect(
      await store.saveChanges(
        changed: [
          opened.singleWhere((memo) => memo.id == 'a').copyWith(isFavorite: true),
        ],
        flagsOnly: true,
      ),
      isFalse,
    );
    expect(store.visible.any((memo) => memo.id == 'a'), isFalse);
    expect(
      await store.saveChanges(
        changed: [
          opened
              .singleWhere((memo) => memo.id == 'b')
              .copyWith(
                content: '둘째 더',
                updatedAt: DateTime.utc(2026, 12, 15, 5),
              ),
        ],
      ),
      isTrue,
    );
    expect(log, contains('b 둘째 더'));
    expect((rows['b']!['memo'] as Map)['content'], '둘째 더');
  });

  test('R6. 한 번도 읽지 못하면 보내지 않고 빈 목록으로 덮지 않는다', () async {
    final methods = <String>[];
    final notices = <WebNoticeKind>[];
    final store = WebMemoStore(
      origin: Uri.parse('http://memo.test'),
      hooks: WebMemoHooks(notice: notices.add),
      client: MockClient((request) async {
        methods.add(request.method);
        return jsonResponse({'error': 'nope'}, 500);
      }),
    );
    expect(await store.loadMemos(), isEmpty);
    final memo = Memo(
      id: 'new',
      content: '남길 글',
      createdAt: DateTime.utc(2026, 12, 15),
      updatedAt: DateTime.utc(2026, 12, 15, 2),
    );
    expect(await store.saveMemos([memo]), isFalse);
    expect(methods, ['GET']);
    expect(store.visible.single.content, '남길 글');
    expect(notices, contains(WebNoticeKind.readBlocked));
  });

  test('R7. 저장이 두 번 실패하면 알림도 두 번이다', () async {
    final notices = <WebNoticeKind>[];
    final store = WebMemoStore(
      origin: Uri.parse('http://memo.test'),
      hooks: WebMemoHooks(notice: notices.add),
      client: MockClient((request) async {
        if (request.method == 'GET') {
          return jsonResponse({'memos': [row('a', '원본', 1)]}, 200);
        }
        throw http.ClientException('offline');
      }),
    );
    final opened = (await store.loadMemos()).single;
    final edited = opened.copyWith(
      content: '한 번',
      updatedAt: DateTime.utc(2026, 12, 15, 3),
    );
    expect(await store.saveChanges(changed: [edited]), isFalse);
    final again = edited.copyWith(
      content: '두 번',
      updatedAt: DateTime.utc(2026, 12, 15, 4),
    );
    expect(await store.saveChanges(changed: [again]), isFalse);
    expect(
      notices.where((kind) => kind == WebNoticeKind.saveFailed).length,
      2,
    );
    expect(store.visible.single.content, '두 번');
  });
}
