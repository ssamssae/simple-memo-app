import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:simple_memo_app/features/web/services/web_memo_store.dart';
import 'package:simple_memo_app/models/memo.dart';

/// T-261215-176 검수 라운드 4. VM 에서 돈다.
/// N·P 실패분의 기준, Q 검색 저장이 옛 실패분을 지움, R 편집 표,
/// S 첫 읽기 전 쓰기, X·Z 표시만 겹치기.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const openedAt = '2026-12-15T01:00:00.000Z';
  const otherAt = '2026-12-15T02:00:00.000Z';

  Map<String, dynamic> row(
    String id,
    String content,
    String updatedAt,
    double sort, {
    bool favorite = false,
  }) {
    return {
      'memo': {
        'id': id,
        'content': content,
        'isFavorite': favorite,
        'createdAt': '2026-12-15T00:00:00.000Z',
        'updatedAt': updatedAt,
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

  String contentOf(Map<String, Map<String, dynamic>> rows, String id) {
    return (rows[id]!['memo'] as Map)['content'] as String;
  }

  bool favoriteOf(Map<String, Map<String, dynamic>> rows, String id) {
    return (rows[id]!['memo'] as Map)['isFavorite'] as bool;
  }

  test('N. 실패한 글은 편집을 닫아도 처음 기준으로만 다시 보낸다', () async {
    final rows = {
      'a': row('a', '원본', openedAt, 1),
      'b': row('b', '둘째', openedAt, 2),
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
        if (!ok) return jsonResponse(stored ?? {'error': 'conflict'}, 409);
        rows[id] = {'memo': memo, 'sortIndex': body['sortIndex']};
        return jsonResponse(rows[id]!, 200);
      }),
    );
    final opened = await store.loadMemos();
    final token = store.beginEdit(opened.singleWhere((memo) => memo.id == 'a'));
    final edited = opened
        .singleWhere((memo) => memo.id == 'a')
        .copyWith(content: '원본 더', updatedAt: DateTime.utc(2026, 12, 15, 3));
    expect(await store.saveChanges(changed: [edited]), isFalse);
    store.endEdit(token);
    rows['a'] = row('a', '다른 기기 글', otherAt, 1);
    offline = false;
    await store.loadMemos();
    expect(contentOf(rows, 'a'), '다른 기기 글');
    expect(
      puts.where((put) => put['id'] == 'a').single['baseUpdatedAt'],
      openedAt,
    );
    puts.clear();
    final other = opened
        .singleWhere((memo) => memo.id == 'b')
        .copyWith(content: '둘째 더', updatedAt: DateTime.utc(2026, 12, 15, 4));
    expect(await store.saveChanges(changed: [other]), isTrue);
    expect(contentOf(rows, 'b'), '둘째 더');
    expect(puts.where((put) => put['id'] == 'a'), isEmpty);
  });

  test('P. 실패 뒤 다시 연 이어 쓰기는 로컬 시각이 아니라 처음 기준으로 저장한다', () async {
    final rows = {'a': row('a', '원본', openedAt, 1)};
    var offline = true;
    final store = WebMemoStore(
      origin: Uri.parse('http://memo.test'),
      client: MockClient((request) async {
        if (request.method == 'GET') {
          return jsonResponse({'memos': rows.values.toList()}, 200);
        }
        if (offline) throw http.ClientException('offline');
        final id = request.url.pathSegments.last;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final memo = Map<String, dynamic>.from(body['memo'] as Map);
        final stored = rows[id];
        final storedAt = stored == null
            ? null
            : (stored['memo'] as Map)['updatedAt'];
        final base = body['baseUpdatedAt'];
        final ok = base == null ? stored == null : storedAt == base;
        if (!ok) return jsonResponse(stored ?? {'error': 'conflict'}, 409);
        rows[id] = {'memo': memo, 'sortIndex': body['sortIndex']};
        return jsonResponse(rows[id]!, 200);
      }),
    );
    final opened = (await store.loadMemos()).single;
    final token = store.beginEdit(opened);
    final failed = opened.copyWith(
      content: '원본 더',
      updatedAt: DateTime.utc(2026, 12, 15, 3),
    );
    expect(await store.saveChanges(changed: [failed]), isFalse);
    store.endEdit(token);
    offline = false;
    final local = failed.copyWith(updatedAt: DateTime.utc(2026, 12, 15, 9));
    store.beginEdit(local);
    expect(
      await store.saveChanges(
        changed: [
          local.copyWith(
            content: '원본 더 더',
            updatedAt: DateTime.utc(2026, 12, 15, 10),
          ),
        ],
      ),
      isTrue,
    );
    expect(contentOf(rows, 'a'), '원본 더 더');
    expect(rows, hasLength(1));
  });

  test('Q. 검색 저장이 성공하면 목록에 남던 옛 실패분을 다시 보내지 않는다', () async {
    final rows = {
      'a': row('a', '원본', openedAt, 1),
      'b': row('b', '둘째', openedAt, 2),
    };
    var offline = true;
    final puts = <String>[];
    final store = WebMemoStore(
      origin: Uri.parse('http://memo.test'),
      client: MockClient((request) async {
        if (request.method == 'GET') {
          return jsonResponse({'memos': rows.values.toList()}, 200);
        }
        if (offline) throw http.ClientException('offline');
        final id = request.url.pathSegments.last;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final memo = Map<String, dynamic>.from(body['memo'] as Map);
        puts.add('$id ${memo['content']}');
        final stored = rows[id];
        final storedAt = stored == null
            ? null
            : (stored['memo'] as Map)['updatedAt'];
        final base = body['baseUpdatedAt'];
        final ok = base == null ? stored == null : storedAt == base;
        if (!ok) return jsonResponse(stored ?? {'error': 'conflict'}, 409);
        rows[id] = {'memo': memo, 'sortIndex': body['sortIndex']};
        return jsonResponse(rows[id]!, 200);
      }),
    );
    final opened = await store.loadMemos();
    final token = store.beginEdit(opened.singleWhere((memo) => memo.id == 'a'));
    expect(
      await store.saveChanges(
        changed: [
          opened
              .singleWhere((memo) => memo.id == 'a')
              .copyWith(content: '원본 더', updatedAt: DateTime.utc(2026, 12, 15, 3)),
        ],
      ),
      isFalse,
    );
    store.endEdit(token);
    offline = false;
    final latest = await store.loadMemos();
    final continued = latest
        .singleWhere((memo) => memo.id == 'a')
        .copyWith(content: '원본 더 더', updatedAt: DateTime.utc(2026, 12, 15, 4));
    expect(await store.saveMemos(replaceMemoInList(latest, continued)), isTrue);
    puts.clear();
    final other = latest
        .singleWhere((memo) => memo.id == 'b')
        .copyWith(content: '둘째 더', updatedAt: DateTime.utc(2026, 12, 15, 5));
    expect(await store.saveChanges(changed: [other]), isTrue);
    expect(contentOf(rows, 'a'), '원본 더 더');
    expect(puts, ['b 둘째 더']);
    expect(rows, hasLength(2));
  });

  test('R. 먼저 닫은 편집은 나중에 연 편집의 기준을 풀지 않는다', () async {
    final rows = {'a': row('a', '원본', openedAt, 1)};
    final entered = Completer<void>();
    final release = Completer<void>();
    final store = WebMemoStore(
      origin: Uri.parse('http://memo.test'),
      client: MockClient((request) async {
        if (request.method == 'GET') {
          return jsonResponse({'memos': rows.values.toList()}, 200);
        }
        final id = request.url.pathSegments.last;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final memo = Map<String, dynamic>.from(body['memo'] as Map);
        if (!entered.isCompleted) entered.complete();
        await release.future;
        final stored = rows[id];
        final storedAt = stored == null
            ? null
            : (stored['memo'] as Map)['updatedAt'];
        final base = body['baseUpdatedAt'];
        final ok = base == null ? stored == null : storedAt == base;
        if (!ok) return jsonResponse(stored ?? {'error': 'conflict'}, 409);
        rows[id] = {'memo': memo, 'sortIndex': body['sortIndex']};
        return jsonResponse(rows[id]!, 200);
      }),
    );
    final opened = (await store.loadMemos()).single;
    final token1 = store.beginEdit(opened);
    final edited = opened.copyWith(
      content: '원본 더',
      updatedAt: DateTime.utc(2026, 12, 15, 3),
    );
    final saving = store.saveChanges(changed: [edited]);
    await entered.future;
    final token2 = store.beginEdit(edited);
    store.endEdit(token1);
    release.complete();
    expect(await saving, isTrue);
    rows['a'] = row('a', '다른 기기 글', otherAt, 1);
    await store.loadMemos();
    expect(
      await store.saveChanges(
        changed: [
          edited.copyWith(
            content: '원본 더 더',
            updatedAt: DateTime.utc(2026, 12, 15, 4),
          ),
        ],
      ),
      isTrue,
    );
    expect(contentOf(rows, 'a'), '다른 기기 글');
    store.endEdit(token2);
  });

  test('S. 첫 읽기가 끝나기 전에 쓴 글도 기존 메모 위에 저장한다', () async {
    final rows = {'z': row('z', '기존', openedAt, 1)};
    final entered = Completer<void>();
    final release = Completer<void>();
    final store = WebMemoStore(
      origin: Uri.parse('http://memo.test'),
      client: MockClient((request) async {
        if (request.method == 'GET') {
          if (!entered.isCompleted) entered.complete();
          await release.future;
          return jsonResponse({'memos': rows.values.toList()}, 200);
        }
        final id = request.url.pathSegments.last;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final memo = Map<String, dynamic>.from(body['memo'] as Map);
        final stored = rows[id];
        final base = body['baseUpdatedAt'];
        final storedAt = stored == null
            ? null
            : (stored['memo'] as Map)['updatedAt'];
        final ok = base == null ? stored == null : storedAt == base;
        if (!ok) return jsonResponse(stored ?? {'error': 'conflict'}, 409);
        rows[id] = {'memo': memo, 'sortIndex': body['sortIndex']};
        return jsonResponse(rows[id]!, 200);
      }),
    );
    final loading = store.loadMemos();
    await entered.future;
    final created = Memo.create(content: '새 글');
    store.beginEdit(created);
    final saving = store.saveChanges(changed: [created]);
    release.complete();
    final shown = await loading;
    expect(await saving, isTrue);
    expect(rows, hasLength(2));
    expect(shown.map((memo) => memo.content), containsAll(['기존', '새 글']));
  });

  test('X. 글이 아닌 표시 변경은 최신 행의 글을 유지한다', () async {
    final rows = {'a': row('a', '원본', openedAt, 1)};
    final store = WebMemoStore(
      origin: Uri.parse('http://memo.test'),
      client: MockClient((request) async {
        if (request.method == 'GET') {
          return jsonResponse({'memos': rows.values.toList()}, 200);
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
        if (!ok) return jsonResponse(stored ?? {'error': 'conflict'}, 409);
        rows[id] = {'memo': memo, 'sortIndex': body['sortIndex']};
        return jsonResponse(rows[id]!, 200);
      }),
    );
    final opened = (await store.loadMemos()).single;
    rows['a'] = row('a', '다른 기기 글', otherAt, 1);
    await store.loadMemos();
    final stale = opened.copyWith(isFavorite: true);
    expect(await store.saveChanges(changed: [stale], flagsOnly: true), isTrue);
    expect(contentOf(rows, 'a'), '다른 기기 글');
    expect(favoriteOf(rows, 'a'), isTrue);
    expect(rows, hasLength(1));
  });

  test('Z. 표시만 바꾼 409 는 사본을 만들지 않고 서버 글에 표시를 얹는다', () async {
    final rows = {'a': row('a', '원본', openedAt, 1)};
    final store = WebMemoStore(
      origin: Uri.parse('http://memo.test'),
      client: MockClient((request) async {
        if (request.method == 'GET') {
          return jsonResponse({'memos': rows.values.toList()}, 200);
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
        if (!ok) return jsonResponse(stored ?? {'error': 'conflict'}, 409);
        rows[id] = {'memo': memo, 'sortIndex': body['sortIndex']};
        return jsonResponse(rows[id]!, 200);
      }),
    );
    final opened = (await store.loadMemos()).single;
    rows['a'] = row('a', '다른 기기 글', otherAt, 1);
    final stale = opened.copyWith(isFavorite: true);
    expect(await store.saveChanges(changed: [stale], flagsOnly: true), isTrue);
    expect(rows, hasLength(1));
    expect(contentOf(rows, 'a'), '다른 기기 글');
    expect(favoriteOf(rows, 'a'), isTrue);
  });
}
