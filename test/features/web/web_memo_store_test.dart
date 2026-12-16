import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:simple_memo_app/features/web/services/web_memo_store.dart';
import 'package:simple_memo_app/models/memo.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const updated = '2026-12-15T01:00:00.000Z';

  Map<String, dynamic> raw(
    String id,
    String content, {
    String? deletedAt,
    List<String>? images,
    Map<String, dynamic>? extra,
    double sort = 1,
  }) {
    return {
      'memo': {
        'id': id,
        'content': content,
        'isFavorite': false,
        'createdAt': '2026-12-15T00:00:00.000Z',
        'updatedAt': updated,
        'deletedAt': ?deletedAt,
        'images': ?images,
        ...?extra,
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

  WebMemoStore open(
    Future<http.Response> Function(http.Request request) handle,
  ) {
    return WebMemoStore(
      client: MockClient(handle),
      origin: Uri.parse('http://memo.test'),
    );
  }

  test('읽기에 실패하면 저장 요청을 보내지 않는다', () async {
    final methods = <String>[];
    final store = open((request) async {
      methods.add(request.method);
      return jsonResponse({'error': 'nope'}, 500);
    });

    expect(await store.loadMemos(), isEmpty);
    final memo = Memo(
      id: 'new',
      content: '새 글',
      createdAt: DateTime.utc(2026, 12, 15),
      updatedAt: DateTime.utc(2026, 12, 15, 2),
    );
    expect(await store.saveMemos([memo]), isFalse);
    expect(methods, ['GET']);
  });

  test('로그인이 만료된 첫 읽기 뒤에도 저장 요청을 보내지 않는다', () async {
    final methods = <String>[];
    final store = open((request) async {
      methods.add(request.method);
      return jsonResponse({}, 401);
    });

    expect(await store.loadMemos(), isEmpty);
    expect(
      await store.saveMemos([
        Memo(
          id: 'new',
          content: '남길 글',
          createdAt: DateTime.utc(2026, 12, 15),
          updatedAt: DateTime.utc(2026, 12, 15, 2),
        ),
      ]),
      isFalse,
    );
    expect(methods, ['GET']);
  });

  test('바뀐 메모만 보내고 순서만 바뀐 메모는 가운데 sortIndex 를 받는다', () async {
    final puts = <Map<String, dynamic>>[];
    final listed = [
      raw('a', '가', sort: 1),
      raw('b', '나', sort: 2),
      raw('c', '다', sort: 3),
    ];
    final store = open((request) async {
      if (request.method == 'GET') {
        return jsonResponse({'memos': listed}, 200);
      }
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      puts.add(body);
      return jsonResponse(
        {'memo': body['memo'], 'sortIndex': body['sortIndex']},
        200,
      );
    });

    final loaded = await store.loadMemos();
    final byId = {for (final memo in loaded) memo.id: memo};
    expect(
      await store.saveMemos([
        byId['a']!.copyWith(
          content: '가고침',
          updatedAt: DateTime.utc(2026, 12, 16),
        ),
        byId['b']!,
        byId['c']!,
      ]),
      isTrue,
    );
    expect(puts, hasLength(1));
    expect((puts.single['memo'] as Map)['id'], 'a');
    expect((puts.single['memo'] as Map)['content'], '가고침');

    puts.clear();
    final again = await store.loadMemos();
    final order = {for (final memo in again) memo.id: memo};
    expect(
      await store.saveMemos([order['a']!, order['c']!, order['b']!]),
      isTrue,
    );
    expect(puts, hasLength(1));
    final moved = puts.single;
    expect((moved['memo'] as Map)['id'], 'c');
    expect(moved['sortIndex'], 1.5);
    expect((moved['memo'] as Map)['updatedAt'], updated);
    expect(moved['baseUpdatedAt'], updated);
  });

  test('409 이면 서버 글과 내 글이 둘 다 남는다', () async {
    final server = raw('a', '서버 글');
    final puts = <Map<String, dynamic>>[];
    final store = open((request) async {
      if (request.method == 'GET') {
        return jsonResponse({'memos': [server]}, 200);
      }
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      puts.add(body);
      final memo = (body['memo'] as Map).cast<String, dynamic>();
      if (memo['id'] == 'a') {
        final serverMemo = Map<String, dynamic>.from(server['memo'] as Map);
        serverMemo['updatedAt'] = '2026-12-15T02:00:00.000Z';
        return jsonResponse({
          'memo': serverMemo,
          'sortIndex': server['sortIndex'],
        }, 409);
      }
      return jsonResponse(
        {'memo': memo, 'sortIndex': body['sortIndex']},
        200,
      );
    });

    final loaded = await store.loadMemos();
    final mine = loaded.single.copyWith(
      content: '내 글',
      updatedAt: DateTime.utc(2026, 12, 16),
    );
    expect(await store.saveMemos([mine]), isTrue);

    final originalPuts = puts.where((body) {
      return (body['memo'] as Map)['id'] == 'a';
    });
    expect(originalPuts, hasLength(1));
    final copies = puts.where((body) {
      final content = (body['memo'] as Map)['content'] as String;
      return content.contains('내 글') &&
          content.contains(WebMemoStore.conflictMarker);
    });
    expect(copies, hasLength(1));
    expect(copies.single['baseUpdatedAt'], isNull);

    final contents = store.cachedMemos.map((memo) => memo.content).toList();
    expect(contents, contains('서버 글'));
    final kept = store.cachedMemos.singleWhere((memo) => memo.content == '서버 글');
    expect(kept.updatedAt.toUtc(), DateTime.utc(2026, 12, 15, 2));
    expect(
      contents.any(
        (content) =>
            content.contains('내 글') &&
            content.contains(WebMemoStore.conflictMarker),
      ),
      isTrue,
    );
  });

  test('내용을 고쳐도 images 와 모르는 값을 남긴다', () async {
    Map<String, dynamic>? sent;
    final store = open((request) async {
      if (request.method == 'GET') {
        return jsonResponse({
          'memos': [
            raw(
              'a',
              '본문',
              images: ['abc.jpg'],
              extra: {'legacyNote': 'stay'},
            ),
          ],
        }, 200);
      }
      sent = jsonDecode(request.body) as Map<String, dynamic>;
      return jsonResponse(
        {'memo': sent!['memo'], 'sortIndex': sent!['sortIndex']},
        200,
      );
    });

    final loaded = await store.loadMemos();
    expect(
      await store.saveMemos([
        loaded.single.copyWith(
          content: '고친 글',
          updatedAt: DateTime.utc(2026, 12, 16),
        ),
      ]),
      isTrue,
    );
    final memo = (sent!['memo'] as Map).cast<String, dynamic>();
    expect(memo['content'], '고친 글');
    expect(memo['images'], ['abc.jpg']);
    expect(memo['legacyNote'], 'stay');
  });

  test('휴지통이 아닌 메모는 목록에서 빠져도 DELETE 하지 않는다', () async {
    final deletes = <String>[];
    final store = open((request) async {
      if (request.method == 'GET') {
        return jsonResponse({
          'memos': [
            raw('keep', '남길 글', sort: 1),
            raw(
              'trash',
              '버릴 글',
              sort: 2,
              deletedAt: '2026-12-15T02:00:00.000Z',
            ),
          ],
        }, 200);
      }
      if (request.method == 'DELETE') {
        deletes.add(request.url.path);
        return jsonResponse({'ok': true}, 200);
      }
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      return jsonResponse(
        {'memo': body['memo'], 'sortIndex': body['sortIndex']},
        200,
      );
    });

    final loaded = await store.loadMemos();
    final keep = loaded.singleWhere((memo) => memo.id == 'keep');
    expect(await store.saveMemos([keep]), isTrue);
    expect(deletes, ['/api/memos/trash']);

    deletes.clear();
    expect(await store.saveMemos(const []), isTrue);
    expect(deletes, isEmpty);
    expect(store.cachedMemos.map((memo) => memo.id), contains('keep'));
  });
}
