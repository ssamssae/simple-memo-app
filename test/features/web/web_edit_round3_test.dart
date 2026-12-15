import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:simple_memo_app/features/web/services/web_memo_store.dart';
import 'package:simple_memo_app/models/memo.dart';

/// T-261215-176 검수 라운드 3. VM 에서 돈다.
/// F 새 메모 기준, G 화면이 연 글의 기준, K 바뀐 메모만 저장,
/// M 실패한 변경만 다시 얹기, I 늦은 읽기가 행을 되돌리지 않기.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const openedAt = '2026-12-15T01:00:00.000Z';
  const otherAt = '2026-12-15T02:00:00.000Z';

  Map<String, dynamic> row(
    String id,
    String content,
    String updatedAt,
    double sort,
  ) {
    return {
      'memo': {
        'id': id,
        'content': content,
        'isFavorite': false,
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

  test('새 메모는 첫 저장 시각을 기준으로 고정해 다른 기기 글을 덮지 않는다', () async {
    final rows = {'z': row('z', '기존', openedAt, 1)};
    final puts = <Map<String, dynamic>>[];
    final store = WebMemoStore(
      origin: Uri.parse('http://memo.test'),
      client: MockClient((request) async {
        if (request.method == 'GET') {
          return jsonResponse({'memos': rows.values.toList()}, 200);
        }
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
    await store.loadMemos();
    final created = Memo.create(content: '새 글');
    final token = store.beginEdit(created);
    expect(await store.saveChanges(changed: [created]), isTrue);
    final savedAt = (rows[created.id]!['memo'] as Map)['updatedAt'];
    rows[created.id] = row('새', '새 글 — 다른 기기에서 고침', otherAt, 2);
    rows[created.id] = {
      'memo': {
        ...(rows[created.id]!['memo'] as Map).cast<String, dynamic>(),
        'id': created.id,
      },
      'sortIndex': rows[created.id]!['sortIndex'],
    };
    await store.loadMemos();
    puts.clear();
    final more = created.copyWith(
      content: '새 글 더',
      updatedAt: DateTime.utc(2026, 12, 15, 3),
    );
    expect(await store.saveChanges(changed: [more]), isTrue);
    expect(contentOf(rows, created.id), '새 글 — 다른 기기에서 고침');
    expect(puts.where((put) => put['id'] == created.id).single['baseUpdatedAt'], savedAt);
    expect(
      rows.values.map((entry) => (entry['memo'] as Map)['content'] as String),
      contains(contains('새 글 더')),
    );
    store.endEdit(token);
  });

  test('화면이 연 옛 글의 시각으로 고정해 다른 기기 글을 덮지 않는다', () async {
    final rows = {'a': row('a', '원본', openedAt, 1)};
    final puts = <Map<String, dynamic>>[];
    final store = WebMemoStore(
      origin: Uri.parse('http://memo.test'),
      client: MockClient((request) async {
        if (request.method == 'GET') {
          return jsonResponse({'memos': rows.values.toList()}, 200);
        }
        final id = request.url.pathSegments.last;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        puts.add({'id': id, ...body});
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
    final opened = (await store.loadMemos()).single;
    rows['a'] = row('a', '다른 기기 글', otherAt, 1);
    await store.loadMemos();
    store.beginEdit(opened);
    puts.clear();
    expect(
      await store.saveMemos([
        opened.copyWith(
          content: '원본 더',
          updatedAt: DateTime.utc(2026, 12, 15, 3),
        ),
      ]),
      isTrue,
    );
    expect(contentOf(rows, 'a'), '다른 기기 글');
    expect(puts.singleWhere((put) => put['id'] == 'a')['baseUpdatedAt'], openedAt);
  });

  test('바뀐 메모만 최신 목록에 얹고 손대지 않은 메모는 그대로 둔다', () async {
    final rows = {
      'a': row('a', '원본', openedAt, 1),
      'b': row('b', '둘째', openedAt, 2),
    };
    final puts = <String>[];
    final store = WebMemoStore(
      origin: Uri.parse('http://memo.test'),
      client: MockClient((request) async {
        if (request.method == 'GET') {
          return jsonResponse({'memos': rows.values.toList()}, 200);
        }
        final id = request.url.pathSegments.last;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final memo = Map<String, dynamic>.from(body['memo'] as Map);
        puts.add('$id ${memo['content']}');
        final storedAt = (rows[id]!['memo'] as Map)['updatedAt'];
        if (body['baseUpdatedAt'] != storedAt) {
          return jsonResponse(rows[id]!, 409);
        }
        rows[id] = {'memo': memo, 'sortIndex': body['sortIndex']};
        return jsonResponse(rows[id]!, 200);
      }),
    );
    final opened = await store.loadMemos();
    rows['b'] = row('b', '둘째 — 다른 기기에서 고침', otherAt, 2);
    await store.loadMemos();
    puts.clear();
    final edited = opened
        .singleWhere((memo) => memo.id == 'a')
        .copyWith(content: '원본 더', updatedAt: DateTime.utc(2026, 12, 15, 3));
    expect(await store.saveChanges(changed: [edited]), isTrue);
    expect(contentOf(rows, 'b'), '둘째 — 다른 기기에서 고침');
    expect(contentOf(rows, 'a'), '원본 더');
    expect(puts, ['a 원본 더']);
  });

  test('저장에 실패한 변경만 다시 읽은 목록 위에 얹고 다른 메모는 덮지 않는다', () async {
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
        final storedAt = (rows[id]!['memo'] as Map)['updatedAt'];
        if (body['baseUpdatedAt'] != storedAt) {
          return jsonResponse(rows[id]!, 409);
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
    rows['b'] = row('b', '둘째 — 다른 기기에서 고침', otherAt, 2);
    final shown = await store.loadMemos();
    expect(shown.singleWhere((memo) => memo.id == 'a').content, '원본 더');
    expect(
      shown.singleWhere((memo) => memo.id == 'b').content,
      '둘째 — 다른 기기에서 고침',
    );
    offline = false;
    puts.clear();
    final continued = edited.copyWith(
      content: '원본 더 더',
      updatedAt: DateTime.utc(2026, 12, 15, 4),
    );
    expect(await store.saveChanges(changed: [continued]), isTrue);
    expect(contentOf(rows, 'b'), '둘째 — 다른 기기에서 고침');
    expect(contentOf(rows, 'a'), '원본 더 더');
    expect(puts, ['a 원본 더 더']);
  });

  test('읽기를 보낸 뒤 저장이 요청되면 늦은 응답으로 행을 되돌리지 않는다', () async {
    final rows = {'a': row('a', '원본 더', otherAt, 1)};
    final entered = Completer<void>();
    final release = Completer<void>();
    var hold = false;
    final store = WebMemoStore(
      origin: Uri.parse('http://memo.test'),
      client: MockClient((request) async {
        if (request.method != 'GET') {
          return jsonResponse({'error': 'unexpected'}, 500);
        }
        if (!hold) return jsonResponse({'memos': rows.values.toList()}, 200);
        if (!entered.isCompleted) entered.complete();
        await release.future;
        return jsonResponse({
          'memos': [row('a', '원본', openedAt, 1)],
        }, 200);
      }),
    );
    await store.loadMemos();
    expect(store.cachedMemos.single.content, '원본 더');
    hold = true;
    final pending = store.loadMemos();
    await entered.future;
    final seen = store.writeGeneration;
    store.noteWrite();
    expect(store.writeGeneration, isNot(seen));
    release.complete();
    await pending;
    expect(store.cachedMemos.single.content, '원본 더');
  });
}
