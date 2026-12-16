import 'dart:async';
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

  group('라운드 5 저장 길', () {
    const t0 = '2026-12-15T01:00:00.000Z';
    const t1 = '2026-12-15T02:00:00.000Z';

    Map<String, dynamic> memoJson(
      String id,
      String content, {
      String at = t0,
      bool favorite = false,
      String? deletedAt,
      String? doneAt,
    }) {
      return {
        'id': id,
        'content': content,
        'isFavorite': favorite,
        'createdAt': '2026-12-15T00:00:00.000Z',
        'updatedAt': at,
        'deletedAt': ?deletedAt,
        'doneAt': ?doneAt,
      };
    }

    WebMemoStore open(
      Map<String, Map<String, Object>> rows, {
      Duration putDelay = Duration.zero,
      Duration conflictDelay = Duration.zero,
      bool Function()? failGet,
      bool Function()? failPut,
      List<String>? log,
    }) {
      return WebMemoStore(
        origin: Uri.parse('http://memo.test'),
        client: MockClient((request) async {
          if (request.method == 'GET') {
            if (failGet?.call() ?? false) {
              log?.add('GET 실패');
              throw http.ClientException('offline');
            }
            log?.add('GET');
            return jsonResponse({
              'memos': [
                for (final entry in rows.entries)
                  {
                    'memo': jsonDecode(jsonEncode(entry.value['memo'])),
                    'sortIndex': entry.value['sortIndex'],
                  },
              ],
            }, 200);
          }
          final id = request.url.pathSegments.last;
          if (failPut?.call() ?? false) {
            log?.add('${request.method} $id 실패');
            throw http.ClientException('offline');
          }
          if (putDelay > Duration.zero) {
            await Future<void>.delayed(putDelay);
          }
          if (request.method == 'DELETE') {
            final memo = rows[id]?['memo'] as Map?;
            final ok = memo != null &&
                memo['deletedAt'] != null &&
                memo['updatedAt'] == request.url.queryParameters['baseUpdatedAt'];
            log?.add('DELETE $id ${ok ? 200 : 409}');
            if (!ok) {
              return jsonResponse(rows[id] ?? {'error': 'conflict'}, 409);
            }
            rows.remove(id);
            return jsonResponse({'ok': true}, 200);
          }
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final memo = Map<String, dynamic>.from(body['memo'] as Map);
          final stored = rows[id];
          final storedAt = stored == null
              ? null
              : (stored['memo'] as Map)['updatedAt'];
          final base = body['baseUpdatedAt'];
          final ok = base == null ? stored == null : storedAt == base;
          log?.add(
            'PUT $id ${ok ? 200 : 409} ${memo['content']} fav=${memo['isFavorite']}',
          );
          if (!ok && conflictDelay > Duration.zero) {
            await Future<void>.delayed(conflictDelay);
          }
          if (!ok) {
            return jsonResponse(stored ?? {'error': 'conflict'}, 409);
          }
          rows[id] = Map<String, Object>.from({
            'memo': Map<String, Object>.from(memo),
            'sortIndex': body['sortIndex'] as Object,
          });
          return jsonResponse(rows[id]!, 200);
        }),
      );
    }

    String textOf(Map<String, Map<String, Object>> rows, String id) =>
        (rows[id]!['memo'] as Map)['content'] as String;

    String? copyText(Map<String, Map<String, Object>> rows) {
      for (final entry in rows.entries) {
        if (entry.key == 'a' || entry.key == 'b') continue;
        return (entry.value['memo'] as Map)['content'] as String;
      }
      return null;
    }

    test('CA. 즐겨찾기를 보내는 중에 끄면 꺼진 채로 남는다', () async {
      final rows = {
        'a': {'memo': memoJson('a', '원본'), 'sortIndex': 1},
      };
      final log = <String>[];
      final store = open(
        rows,
        putDelay: const Duration(milliseconds: 80),
        log: log,
      );
      final opened = await store.loadMemos();
      final first = store.saveChanges(
        changed: [opened.single.copyWith(isFavorite: true)],
        flagsOnly: true,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final second = store.saveChanges(
        changed: [store.visible.single.copyWith(isFavorite: false)],
        flagsOnly: true,
      );
      await first;
      await second;
      expect((rows['a']!['memo'] as Map)['isFavorite'], isFalse);
      expect(log.any((line) => line.contains('fav=true')), isTrue);
      expect(log.last, contains('fav=false'));
    });

    test('CB. 글을 보내는 중에 원래 글로 되돌리면 서버는 원본이다', () async {
      final rows = {
        'a': {'memo': memoJson('a', '원본'), 'sortIndex': 1},
      };
      final log = <String>[];
      final store = open(
        rows,
        putDelay: const Duration(milliseconds: 80),
        log: log,
      );
      final opened = await store.loadMemos();
      final first = store.saveChanges(
        changed: [
          opened.single.copyWith(
            content: '원본 더',
            updatedAt: DateTime.utc(2026, 12, 15, 3),
          ),
        ],
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final second = store.saveChanges(changed: [opened.single]);
      await first;
      await second;
      expect(textOf(rows, 'a'), '원본');
      expect(log.any((line) => line.contains('200 원본 더')), isTrue);
      expect(log.last, contains('200 원본 fav'));
    });

    test('CC. 충돌 사본이 생긴 뒤 원본 즐겨찾기는 원본으로 간다', () async {
      final rows = {
        'a': {'memo': memoJson('a', '원본'), 'sortIndex': 1},
        'b': {'memo': memoJson('b', '둘째'), 'sortIndex': 2},
      };
      final store = open(rows);
      final opened = await store.loadMemos();
      rows['a'] = {'memo': memoJson('a', '다른 기기 글', at: t1), 'sortIndex': 1};
      await store.saveChanges(
        changed: [
          opened.singleWhere((memo) => memo.id == 'a').copyWith(
            content: '원본 내가 쓴 글',
            updatedAt: DateTime.utc(2026, 12, 15, 3),
          ),
        ],
      );
      final server = store.visible.singleWhere((memo) => memo.id == 'a');
      expect(
        await store.saveChanges(
          changed: [server.copyWith(isFavorite: true)],
          flagsOnly: true,
        ),
        isTrue,
      );
      expect(textOf(rows, 'a'), '다른 기기 글');
      expect((rows['a']!['memo'] as Map)['isFavorite'], isTrue);
      expect(copyText(rows), contains('원본 내가 쓴 글'));
      expect(copyText(rows), isNot(contains('다른 기기 글')));
    });

    test('CD. 충돌 사본이 생긴 뒤 원본 삭제는 원본으로 간다', () async {
      final rows = {
        'a': {'memo': memoJson('a', '원본'), 'sortIndex': 1},
        'b': {'memo': memoJson('b', '둘째'), 'sortIndex': 2},
      };
      final store = open(rows);
      final opened = await store.loadMemos();
      rows['a'] = {'memo': memoJson('a', '다른 기기 글', at: t1), 'sortIndex': 1};
      await store.saveChanges(
        changed: [
          opened.singleWhere((memo) => memo.id == 'a').copyWith(
            content: '원본 내가 쓴 글',
            updatedAt: DateTime.utc(2026, 12, 15, 3),
          ),
        ],
      );
      final server = store.visible.singleWhere((memo) => memo.id == 'a');
      await store.saveChanges(
        changed: [server.copyWith(deletedAt: DateTime.utc(2026, 12, 16))],
        flagsOnly: true,
      );
      expect((rows['a']!['memo'] as Map)['deletedAt'], isNotNull);
      expect(copyText(rows), contains('원본 내가 쓴 글'));
    });

    test('CM. 충돌 사본이 생긴 뒤 원본을 이어 쓰면 원본 글이 바뀐다', () async {
      final rows = {
        'a': {'memo': memoJson('a', '원본'), 'sortIndex': 1},
        'b': {'memo': memoJson('b', '둘째'), 'sortIndex': 2},
      };
      final store = open(rows);
      final opened = await store.loadMemos();
      rows['a'] = {'memo': memoJson('a', '다른 기기 글', at: t1), 'sortIndex': 1};
      await store.saveChanges(
        changed: [
          opened.singleWhere((memo) => memo.id == 'a').copyWith(
            content: '원본 내가 쓴 글',
            updatedAt: DateTime.utc(2026, 12, 15, 3),
          ),
        ],
      );
      final server = store.visible.singleWhere((memo) => memo.id == 'a');
      await store.saveChanges(
        changed: [
          server.copyWith(
            content: '다른 기기 글 이어서',
            updatedAt: DateTime.utc(2026, 12, 15, 4),
          ),
        ],
      );
      expect(textOf(rows, 'a'), '다른 기기 글 이어서');
      expect(copyText(rows), contains('원본 내가 쓴 글'));
    });

    test('CE. 완료를 연달아 풀어도 다른 기기 글을 덮지 않는다', () async {
      final rows = {
        'a': {
          'memo': memoJson('a', '원본', doneAt: t0),
          'sortIndex': 1,
        },
        'b': {
          'memo': memoJson('b', '둘째', doneAt: t0),
          'sortIndex': 2,
        },
      };
      final log = <String>[];
      final store = open(
        rows,
        putDelay: const Duration(milliseconds: 80),
        log: log,
      );
      await store.loadMemos();
      rows['a'] = {
        'memo': memoJson('a', '다른 기기 글', at: t1, doneAt: t0),
        'sortIndex': 1,
      };
      List<Memo> undone(String id) => [
        for (final memo in store.visible)
          memo.id == id ? memo.copyWith(doneAt: null) : memo,
      ];
      final first = store.saveMemos(undone('a'));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final second = store.saveMemos(undone('b'));
      await first;
      await second;
      expect(textOf(rows, 'a'), '다른 기기 글');
      expect((rows['a']!['memo'] as Map)['doneAt'], isNull);
      expect((rows['b']!['memo'] as Map)['doneAt'], isNull);
      expect(log.any((line) => line.startsWith('PUT a 200 원본 ')), isFalse);
    });

    test('CF. 첫 읽기가 실패해도 다음 읽기 성공 뒤 저장한다', () async {
      final rows = {
        'a': {'memo': memoJson('a', '원본'), 'sortIndex': 1},
      };
      var failGet = true;
      final log = <String>[];
      final store = open(rows, failGet: () => failGet, log: log);
      expect(await store.loadMemos(), isEmpty);
      failGet = false;
      final opened = await store.loadMemos();
      await store.saveChanges(
        changed: [
          opened.single.copyWith(
            content: '원본 길게 쓴 글',
            updatedAt: DateTime.utc(2026, 12, 15, 3),
          ),
        ],
      );
      expect(textOf(rows, 'a'), '원본 길게 쓴 글');
      expect(log.any((line) => line.contains('PUT a 200 원본 길게 쓴 글')), isTrue);
    });

    test('CG. 휴지통 비우기가 실패해도 다시 읽으면 지운다', () async {
      final rows = {
        'a': {
          'memo': memoJson('a', '원본', deletedAt: t0),
          'sortIndex': 1,
        },
        'b': {'memo': memoJson('b', '둘째'), 'sortIndex': 2},
      };
      var failPut = true;
      final log = <String>[];
      final store = open(rows, failPut: () => failPut, log: log);
      await store.loadMemos();
      await store.saveMemos([
        for (final memo in store.visible)
          if (memo.deletedAt == null) memo,
      ]);
      failPut = false;
      await store.loadMemos();
      expect(rows.containsKey('a'), isFalse);
      expect(log, contains('DELETE a 200'));
    });

    test('CJ. 표시 변경이 다른 기기 글에 얹히면 이어 쓴 글은 사본이 된다', () async {
      final rows = {
        'a': {'memo': memoJson('a', '원본'), 'sortIndex': 1},
      };
      var failPut = false;
      final store = open(rows, failPut: () => failPut);
      final opened = await store.loadMemos();
      failPut = true;
      await store.saveChanges(
        changed: [opened.single.copyWith(isFavorite: true)],
        flagsOnly: true,
      );
      failPut = false;
      rows['a'] = {'memo': memoJson('a', '다른 기기 글', at: t1), 'sortIndex': 1};
      final token = store.beginEdit(store.visible.single);
      await store.loadMemos();
      await store.saveChanges(
        changed: [
          store.visible.single.copyWith(
            content: '원본 이어서',
            updatedAt: DateTime.utc(2026, 12, 15, 4),
          ),
        ],
      );
      store.endEdit(token);
      expect(textOf(rows, 'a'), '다른 기기 글');
      expect(copyText(rows), contains('원본 이어서'));
    });

    test('CK. 즐겨찾기 충돌이 오가는 동안 이어 쓰면 사본이 된다', () async {
      final rows = {
        'a': {'memo': memoJson('a', '원본'), 'sortIndex': 1},
      };
      final store = open(
        rows,
        conflictDelay: const Duration(milliseconds: 80),
      );
      final opened = await store.loadMemos();
      rows['a'] = {'memo': memoJson('a', '다른 기기 글', at: t1), 'sortIndex': 1};
      final first = store.saveChanges(
        changed: [opened.single.copyWith(isFavorite: true)],
        flagsOnly: true,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      store.beginEdit(store.visible.single);
      final second = store.saveChanges(
        changed: [
          opened.single.copyWith(
            content: '원본 이어서',
            updatedAt: DateTime.utc(2026, 12, 15, 4),
          ),
        ],
      );
      await first;
      await second;
      expect(textOf(rows, 'a'), '다른 기기 글');
      expect(copyText(rows), contains('원본 이어서'));
    });

    test('CN. 보내는 중에 이어 쓴 마지막 글이 남는다', () async {
      final rows = {
        'a': {'memo': memoJson('a', '원본'), 'sortIndex': 1},
      };
      final store = open(rows, putDelay: const Duration(milliseconds: 80));
      final opened = await store.loadMemos();
      final first = store.saveChanges(
        changed: [
          opened.single.copyWith(
            content: '하나',
            updatedAt: DateTime.utc(2026, 12, 15, 3),
          ),
        ],
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final second = store.saveChanges(
        changed: [
          opened.single.copyWith(
            content: '하나 둘',
            updatedAt: DateTime.utc(2026, 12, 15, 4),
          ),
        ],
      );
      await first;
      await second;
      final token = store.beginEdit(store.visible.single);
      await store.saveChanges(
        changed: [
          store.visible.single.copyWith(
            content: '하나 둘 셋',
            updatedAt: DateTime.utc(2026, 12, 15, 5),
          ),
        ],
      );
      store.endEdit(token);
      expect(rows.length, 1);
      expect(textOf(rows, 'a'), '하나 둘 셋');
    });
  });

  group('라운드 6 저장 길', () {
    const t0 = '2026-12-15T01:00:00.000Z';
    const t1 = '2026-12-15T02:00:00.000Z';
    const t4 = '2026-12-15T04:00:00.000Z';

    Map<String, dynamic> memoJson(
      String id,
      String content, {
      String at = t0,
      bool favorite = false,
      String? deletedAt,
    }) {
      return {
        'id': id,
        'content': content,
        'isFavorite': favorite,
        'createdAt': '2026-12-15T00:00:00.000Z',
        'updatedAt': at,
        'deletedAt': ?deletedAt,
      };
    }

    WebMemoStore open(
      Map<String, Map<String, Object>> rows, {
      List<Duration>? delay,
      bool Function()? failPut,
      List<String>? log,
      List<String>? notices,
    }) {
      return WebMemoStore(
        origin: Uri.parse('http://memo.test'),
        hooks: WebMemoHooks(
          saveFailed: (value) {
            if (value) notices?.add('save');
          },
        ),
        client: MockClient((request) async {
          if (request.method == 'GET') {
            log?.add('GET');
            return jsonResponse({
              'memos': [
                for (final entry in rows.entries)
                  {
                    'memo': jsonDecode(jsonEncode(entry.value['memo'])),
                    'sortIndex': entry.value['sortIndex'],
                  },
              ],
            }, 200);
          }
          final id = request.url.pathSegments.last;
          if (failPut?.call() ?? false) {
            log?.add('${request.method} $id 실패');
            throw http.ClientException('offline');
          }
          final wait = delay == null || delay.isEmpty
              ? Duration.zero
              : delay.first;
          if (wait > Duration.zero) {
            await Future<void>.delayed(wait);
          }
          if (request.method == 'DELETE') {
            final memo = rows[id]?['memo'] as Map?;
            final ok = memo != null &&
                memo['deletedAt'] != null &&
                memo['updatedAt'] == request.url.queryParameters['baseUpdatedAt'];
            log?.add('DELETE $id ${ok ? 200 : 409}');
            if (!ok) {
              return jsonResponse(rows[id] ?? {'error': 'conflict'}, 409);
            }
            rows.remove(id);
            return jsonResponse({'ok': true}, 200);
          }
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final memo = Map<String, dynamic>.from(body['memo'] as Map);
          final stored = rows[id];
          final storedAt = stored == null
              ? null
              : (stored['memo'] as Map)['updatedAt'];
          final base = body['baseUpdatedAt'];
          final ok = base == null ? stored == null : storedAt == base;
          log?.add('PUT $id ${ok ? 200 : 409} ${memo['content']}');
          if (!ok) {
            return jsonResponse(stored ?? {'error': 'conflict'}, 409);
          }
          rows[id] = Map<String, Object>.from({
            'memo': Map<String, Object>.from(memo),
            'sortIndex': body['sortIndex'] as Object,
          });
          return jsonResponse(rows[id]!, 200);
        }),
      );
    }

    String textOf(Map<String, Map<String, Object>> rows, String id) =>
        (rows[id]!['memo'] as Map)['content'] as String;

    List<String> texts(Map<String, Map<String, Object>> rows) => [
      for (final row in rows.values) (row['memo'] as Map)['content'] as String,
    ];

    test('DA. 두 번째 충돌도 새 사본으로 남긴다', () async {
      final rows = {
        'a': {'memo': memoJson('a', '원본'), 'sortIndex': 1},
      };
      final store = open(rows);
      final opened = await store.loadMemos();
      rows['a'] = {'memo': memoJson('a', '다른 기기 글', at: t1), 'sortIndex': 1};
      await store.saveChanges(
        changed: [
          opened.single.copyWith(
            content: '내 글',
            updatedAt: DateTime.utc(2026, 12, 15, 3),
          ),
        ],
      );
      final again = store.visible.singleWhere((memo) => memo.id == 'a');
      final token = store.beginEdit(again);
      rows['a'] = {'memo': memoJson('a', '다른 기기 글 둘', at: t4), 'sortIndex': 1};
      await store.saveChanges(
        changed: [
          again.copyWith(
            content: '다른 기기 글 + 내가 새로 쓴 글',
            updatedAt: DateTime.utc(2026, 12, 15, 5),
          ),
        ],
      );
      store.endEdit(token);
      expect(textOf(rows, 'a'), '다른 기기 글 둘');
      expect(texts(rows).any((text) => text.contains('내 글')), isTrue);
      expect(
        texts(rows).any((text) => text.contains('다른 기기 글 + 내가 새로 쓴 글')),
        isTrue,
      );
    });

    test('DA2. 두 번째 충돌이 오가는 동안 더 써도 앞 사본을 덮지 않는다', () async {
      final rows = {
        'a': {'memo': memoJson('a', '원본'), 'sortIndex': 1},
      };
      final delay = <Duration>[Duration.zero];
      final store = open(rows, delay: delay);
      final opened = await store.loadMemos();
      rows['a'] = {'memo': memoJson('a', '다른 기기 글', at: t1), 'sortIndex': 1};
      await store.saveChanges(
        changed: [
          opened.single.copyWith(
            content: '내 글',
            updatedAt: DateTime.utc(2026, 12, 15, 3),
          ),
        ],
      );
      final firstFork = store.visible.singleWhere((memo) => memo.id != 'a').id;
      final again = store.visible.singleWhere((memo) => memo.id == 'a');
      final token = store.beginEdit(again);
      rows['a'] = {'memo': memoJson('a', '다른 기기 글 둘', at: t4), 'sortIndex': 1};
      delay[0] = const Duration(milliseconds: 80);
      final first = store.saveChanges(
        changed: [
          again.copyWith(
            content: '새로 쓴 글',
            updatedAt: DateTime.utc(2026, 12, 15, 5),
          ),
        ],
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final second = store.saveChanges(
        changed: [
          again.copyWith(
            content: '새로 쓴 글 더',
            updatedAt: DateTime.utc(2026, 12, 15, 6),
          ),
        ],
      );
      await first;
      await second;
      store.endEdit(token);
      await store.loadMemos();
      expect(textOf(rows, firstFork), contains('내 글'));
      expect(textOf(rows, firstFork), isNot(contains('새로 쓴 글')));
      expect(textOf(rows, 'a'), '다른 기기 글 둘');
      expect(texts(rows).any((text) => text.contains('새로 쓴 글 더')), isTrue);
    });

    test('DB. 안 간 휴지통 표시도 영구 삭제까지 보낸다', () async {
      final rows = {
        'a': {'memo': memoJson('a', '원본'), 'sortIndex': 1},
        'b': {'memo': memoJson('b', '둘째'), 'sortIndex': 2},
      };
      final notices = <String>[];
      var failPut = true;
      final store = open(rows, failPut: () => failPut, notices: notices);
      await store.loadMemos();
      final before = notices.length;
      await store.saveChanges(
        changed: [
          store.visible.singleWhere((memo) => memo.id == 'a').copyWith(
            deletedAt: DateTime.utc(2026, 12, 16),
          ),
        ],
        flagsOnly: true,
      );
      expect(
        await store.saveChanges(changed: const [], removed: ['a']),
        isFalse,
      );
      expect(notices.length, greaterThan(before));
      expect(store.visible.any((memo) => memo.content == '원본'), isFalse);
      failPut = false;
      await store.loadMemos();
      expect(rows.containsKey('a'), isFalse);
      expect(store.visible.any((memo) => memo.content == '원본'), isFalse);
      expect(textOf(rows, 'b'), '둘째');
    });

    test('DB. 휴지통 글이 바뀌면 영구 삭제하지 않는다', () async {
      final rows = {
        'a': {
          'memo': memoJson('a', '원본', deletedAt: t0),
          'sortIndex': 1,
        },
      };
      var failPut = true;
      final log = <String>[];
      final store = open(rows, failPut: () => failPut, log: log);
      await store.loadMemos();
      await store.saveChanges(changed: const [], removed: ['a']);
      rows['a'] = {
        'memo': memoJson('a', '다른 기기 글', at: t1, deletedAt: t1),
        'sortIndex': 1,
      };
      failPut = false;
      log.clear();
      await store.loadMemos();
      expect(textOf(rows, 'a'), '다른 기기 글');
      expect(store.visible.single.content, '다른 기기 글');
      expect(log.any((line) => line.startsWith('DELETE a 200')), isFalse);
    });

    test('DC. 순서만 저장한 200 은 편집 기준을 옮기지 않는다', () async {
      final rows = {
        'a': {'memo': memoJson('a', '원본'), 'sortIndex': 1},
        'b': {'memo': memoJson('b', '둘째'), 'sortIndex': 2},
        'c': {'memo': memoJson('c', '셋째'), 'sortIndex': 3},
      };
      var failPut = true;
      final store = open(rows, failPut: () => failPut);
      await store.loadMemos();
      await store.saveChanges(changed: const [], order: ['b', 'c', 'a']);
      failPut = false;
      final opened = store.visible.singleWhere((memo) => memo.id == 'a');
      final token = store.beginEdit(opened);
      rows['a'] = {'memo': memoJson('a', '다른 기기 글', at: t1), 'sortIndex': 1};
      await store.loadMemos();
      await store.saveChanges(
        changed: [
          opened.copyWith(
            content: '원본 이어서',
            updatedAt: DateTime.utc(2026, 12, 15, 5),
          ),
        ],
      );
      store.endEdit(token);
      expect(textOf(rows, 'a'), '다른 기기 글');
      expect(texts(rows).any((text) => text.contains('원본 이어서')), isTrue);
    });

    test('DE. 없는 메모의 표시 변경은 사본을 만들지 않는다', () async {
      final rows = {
        'a': {'memo': memoJson('a', '원본'), 'sortIndex': 1},
        'b': {'memo': memoJson('b', '둘째'), 'sortIndex': 2},
      };
      var failPut = true;
      final store = open(rows, failPut: () => failPut);
      await store.loadMemos();
      await store.saveChanges(
        changed: [
          store.visible.singleWhere((memo) => memo.id == 'a').copyWith(
            isFavorite: true,
          ),
        ],
        flagsOnly: true,
      );
      failPut = false;
      rows.remove('a');
      await store.loadMemos();
      expect(rows.keys.toList(), ['b']);
      expect(textOf(rows, 'b'), '둘째');
    });

    test('DF. 안 고치고 저장하면 옛 글 사본을 만들지 않는다', () async {
      final rows = {
        'a': {'memo': memoJson('a', '원본'), 'sortIndex': 1},
      };
      final log = <String>[];
      final store = open(rows, log: log);
      await store.loadMemos();
      final opened = store.visible.single;
      final token = store.beginEdit(opened);
      rows['a'] = {'memo': memoJson('a', '다른 기기 글', at: t1), 'sortIndex': 1};
      await store.loadMemos();
      log.clear();
      await store.saveChanges(changed: [opened]);
      store.endEdit(token);
      expect(log.where((line) => line.startsWith('PUT')), isEmpty);
      expect(rows.length, 1);
      expect(textOf(rows, 'a'), '다른 기기 글');
    });

    test('DS. 충돌 사본도 영구 삭제된다', () async {
      final rows = {
        'a': {'memo': memoJson('a', '원본'), 'sortIndex': 1},
      };
      final store = open(rows);
      final opened = await store.loadMemos();
      rows['a'] = {'memo': memoJson('a', '다른 기기 글', at: t1), 'sortIndex': 1};
      await store.saveChanges(
        changed: [
          opened.single.copyWith(
            content: '내 글',
            updatedAt: DateTime.utc(2026, 12, 15, 3),
          ),
        ],
      );
      final fork = store.visible.singleWhere((memo) => memo.id != 'a');
      await store.saveChanges(
        changed: [fork.copyWith(deletedAt: DateTime.utc(2026, 12, 16))],
        flagsOnly: true,
      );
      expect(
        await store.saveChanges(changed: const [], removed: [fork.id]),
        isTrue,
      );
      expect(rows.containsKey(fork.id), isFalse);
      expect(textOf(rows, 'a'), '다른 기기 글');
    });
  });

  group('라운드 7 저장 길', () {
    const otherAt = '2026-12-15T02:00:00.000Z';

    test('EA. 끊긴 동안 고치고 영구 삭제하면 실패를 알리고 복구 뒤 없다', () async {
      final rows = <String, Map<String, dynamic>>{
        'a': row('a', '원본', 1),
        'b': row('b', '둘째', 2),
      };
      var offline = false;
      final notices = <WebNoticeKind>[];
      final store = WebMemoStore(
        origin: Uri.parse('http://memo.test'),
        hooks: WebMemoHooks(notice: notices.add),
        client: MockClient((request) async {
          if (request.method == 'GET') {
            return jsonResponse({'memos': rows.values.toList()}, 200);
          }
          if (offline) throw http.ClientException('offline');
          final id = request.url.pathSegments.last;
          if (request.method == 'DELETE') {
            final memo = rows[id]?['memo'] as Map?;
            final ok =
                memo != null &&
                memo['deletedAt'] != null &&
                memo['updatedAt'] == request.url.queryParameters['baseUpdatedAt'];
            if (!ok) {
              return jsonResponse(rows[id] ?? {'error': 'conflict'}, 409);
            }
            rows.remove(id);
            return jsonResponse({'ok': true}, 200);
          }
          final body = jsonDecode(request.body) as Map<String, dynamic>;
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

      await store.loadMemos();
      offline = true;
      expect(
        await store.saveChanges(
          changed: [
            store.visible.singleWhere((memo) => memo.id == 'a').copyWith(
              content: '원본 더',
              updatedAt: DateTime.utc(2026, 12, 15, 3),
            ),
          ],
        ),
        isFalse,
      );
      expect(
        await store.saveChanges(
          changed: [
            store.visible.singleWhere((memo) => memo.id == 'a').copyWith(
              deletedAt: DateTime.utc(2026, 12, 16),
            ),
          ],
          flagsOnly: true,
        ),
        isFalse,
      );
      final before = notices.length;
      expect(
        await store.saveChanges(changed: const [], removed: ['a']),
        isFalse,
      );
      expect(notices.skip(before), contains(WebNoticeKind.saveFailed));
      expect(store.visible.any((memo) => memo.id == 'a'), isFalse);
      offline = false;
      await store.loadMemos();
      expect(rows.containsKey('a'), isFalse);
      expect(
        store.visible.any(
          (memo) => memo.content == '원본' || memo.content == '원본 더',
        ),
        isFalse,
      );
      expect((rows['b']!['memo'] as Map)['content'], '둘째');
    });

    test('EJ. 순서 저장이 오가는 동안 자동 저장은 다른 기기 글을 덮지 않는다', () async {
      final rows = <String, Map<String, dynamic>>{
        'a': row('a', '원본', 1),
        'b': row('b', '둘째', 2),
        'c': row('c', '셋째', 3),
      };
      var offline = false;
      final hold = Completer<void>();
      final entered = Completer<void>();
      var holdPuts = true;
      final notices = <WebNoticeKind>[];
      final store = WebMemoStore(
        origin: Uri.parse('http://memo.test'),
        hooks: WebMemoHooks(notice: notices.add),
        client: MockClient((request) async {
          if (request.method == 'GET') {
            return jsonResponse({'memos': rows.values.toList()}, 200);
          }
          if (offline) throw http.ClientException('offline');
          if (holdPuts) {
            if (!entered.isCompleted) entered.complete();
            await hold.future;
          }
          final id = request.url.pathSegments.last;
          final body = jsonDecode(request.body) as Map<String, dynamic>;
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

      await store.loadMemos();
      offline = true;
      expect(
        await store.saveChanges(changed: const [], order: ['b', 'c', 'a']),
        isFalse,
      );
      offline = false;
      final opened = store.visible.singleWhere((memo) => memo.id == 'a');
      final token = store.beginEdit(opened);
      rows['a'] = row('a', '다른 기기 글', 1, at: otherAt);
      final reload = store.loadMemos();
      await entered.future;
      holdPuts = false;
      final save = store.saveChanges(
        changed: [
          opened.copyWith(
            content: '원본 이어서',
            updatedAt: DateTime.utc(2026, 12, 15, 5),
          ),
        ],
      );
      hold.complete();
      await reload;
      await save;
      store.endEdit(token);
      expect((rows['a']!['memo'] as Map)['content'], '다른 기기 글');
      expect(
        rows.values.any((entry) {
          final text = (entry['memo'] as Map)['content'] as String;
          return text.contains('원본 이어서') &&
              text.contains(WebMemoStore.conflictMarker);
        }),
        isTrue,
      );
      expect(notices, contains(WebNoticeKind.conflict));
    });
  });
}
