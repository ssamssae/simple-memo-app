import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:simple_memo_app/features/web/services/web_memo_store.dart';
import 'package:simple_memo_app/models/memo.dart';

/// T-261215-176 검수 라운드 2. VM 에서 돈다.
/// A·D 기준 고정, B 사본 이어 쓰기, C 손대지 않은 메모 보존.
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

  _Desk openDesk(Map<String, Map<String, dynamic>> rows) {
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
        final base = body['baseUpdatedAt'];
        final stored = rows[id];
        final storedAt = stored == null
            ? null
            : (stored['memo'] as Map)['updatedAt'];
        final ok = base == null ? stored == null : storedAt == base;
        if (!ok) {
          if (stored == null) return jsonResponse({'error': 'conflict'}, 409);
          return jsonResponse(stored, 409);
        }
        rows[id] = {'memo': memo, 'sortIndex': body['sortIndex']};
        return jsonResponse(rows[id]!, 200);
      }),
    );
    return _Desk(store, rows, puts);
  }

  String contentOf(Map<String, Map<String, dynamic>> rows, String id) {
    return (rows[id]!['memo'] as Map)['content'] as String;
  }

  test('편집 중 다시 읽어도 다른 기기 글을 덮지 않는다', () async {
    final rows = {'a': row('a', '원본', openedAt, 1)};
    final desk = openDesk(rows);
    final opened = (await desk.store.loadMemos()).single;
    desk.store.beginEdit(opened);
    rows['a'] = row('a', '다른 기기 글', otherAt, 1);
    await desk.store.loadMemos();
    desk.puts.clear();

    final edited = opened.copyWith(
      content: '원본 더',
      updatedAt: DateTime.utc(2026, 12, 15, 3),
    );
    expect(await desk.store.saveMemos([edited]), isTrue);
    expect(contentOf(rows, 'a'), '다른 기기 글');
    final putA = desk.puts.where((put) => put['id'] == 'a').single;
    expect(putA['baseUpdatedAt'], openedAt);
    expect(
      desk.puts.any((put) {
        final text = (put['memo'] as Map)['content'] as String;
        return text.contains('원본 더') && text.contains(WebMemoStore.conflictMarker);
      }),
      isTrue,
    );
  });

  test('최신 행과 같으면 고정 중에도 PUT 하지 않는다', () async {
    final rows = {'a': row('a', '원본', openedAt, 1)};
    final desk = openDesk(rows);
    final opened = (await desk.store.loadMemos()).single;
    desk.store.beginEdit(opened);
    rows['a'] = row('a', '다른 기기 글', otherAt, 1);
    final latest = await desk.store.loadMemos();
    desk.puts.clear();
    expect(await desk.store.saveMemos(latest), isTrue);
    expect(desk.puts, isEmpty);
    expect(contentOf(rows, 'a'), '다른 기기 글');
  });

  test('이 탭의 저장이 성공하면 다음 PUT 기준은 그 updatedAt 이다', () async {
    final rows = {'a': row('a', '원본', openedAt, 1)};
    final desk = openDesk(rows);
    final opened = (await desk.store.loadMemos()).single;
    desk.store.beginEdit(opened);
    final firstAt = DateTime.utc(2026, 12, 15, 3);
    expect(
      await desk.store.saveMemos([
        opened.copyWith(content: '하나', updatedAt: firstAt),
      ]),
      isTrue,
    );
    desk.puts.clear();
    expect(
      await desk.store.saveMemos([
        opened.copyWith(content: '둘', updatedAt: DateTime.utc(2026, 12, 15, 4)),
      ]),
      isTrue,
    );
    expect(desk.puts, hasLength(1));
    expect(desk.puts.single['baseUpdatedAt'], firstAt.toIso8601String());
    expect(contentOf(rows, 'a'), '둘');
  });

  test('편집을 닫으면 고정 기준을 푼다', () async {
    final rows = {'a': row('a', '원본', openedAt, 1)};
    final desk = openDesk(rows);
    final opened = (await desk.store.loadMemos()).single;
    final token = desk.store.beginEdit(opened);
    desk.store.endEdit(token);
    rows['a'] = row('a', '다른 기기 글', otherAt, 1);
    await desk.store.loadMemos();
    final edited = opened.copyWith(
      content: '원본 더',
      updatedAt: DateTime.utc(2026, 12, 15, 3),
    );
    expect(await desk.store.saveMemos([edited]), isTrue);
    expect(contentOf(rows, 'a'), '원본 더');
  });

  test('충돌 사본으로 이어 쓴 글은 서버에 남고 다른 기기 글은 남는다', () async {
    final rows = {'a': row('a', '원본', openedAt, 1)};
    final desk = openDesk(rows);
    final opened = (await desk.store.loadMemos()).single;
    final token = desk.store.beginEdit(opened);
    rows['a'] = row('a', '다른 기기 글', otherAt, 1);
    final latest = await desk.store.loadMemos();
    final mine = opened.copyWith(
      content: '내 글',
      updatedAt: DateTime.utc(2026, 12, 15, 3),
    );
    expect(await desk.store.saveMemos(replaceMemoInList(latest, mine)), isTrue);
    expect(contentOf(rows, 'a'), '다른 기기 글');

    final afterConflict = await desk.store.loadMemos();
    final fork = afterConflict.singleWhere((memo) => memo.id != 'a');
    final continued = fork.copyWith(
      content: '${fork.content} 이어서',
      updatedAt: DateTime.utc(2026, 12, 15, 4),
    );
    final again = await desk.store.loadMemos();
    expect(
      await desk.store.saveMemos(replaceMemoInList(again, continued)),
      isTrue,
    );
    expect(contentOf(rows, 'a'), '다른 기기 글');
    final savedFork = rows.values
        .map((entry) => (entry['memo'] as Map)['content'] as String)
        .singleWhere((text) => text.contains('이어서'));
    expect(savedFork, contains('내 글 이어서'));
    desk.store.endEdit(token);
  });

  test('손대지 않은 메모는 옛 글로 되돌리지 않는다', () async {
    final rows = {
      'a': row('a', '원본', openedAt, 1),
      'b': row('b', '둘째', openedAt, 2),
    };
    final desk = openDesk(rows);
    final opened = await desk.store.loadMemos();
    desk.store.beginEdit(opened.singleWhere((memo) => memo.id == 'a'));
    rows['b'] = row('b', '둘째 — 다른 기기에서 고침', otherAt, 2);
    final latest = await desk.store.loadMemos();
    final edited = opened
        .singleWhere((memo) => memo.id == 'a')
        .copyWith(content: '원본 더', updatedAt: DateTime.utc(2026, 12, 15, 3));
    desk.puts.clear();
    expect(await desk.store.saveMemos(replaceMemoInList(latest, edited)), isTrue);
    expect(contentOf(rows, 'b'), '둘째 — 다른 기기에서 고침');
    expect(contentOf(rows, 'a'), '원본 더');
    expect(desk.puts.map((put) => put['id']), ['a']);
  });

  test('목록에 없는 사본 id 도 저장 목록에 들어간다', () {
    final opened = Memo(
      id: 'a',
      content: '원본',
      createdAt: DateTime.utc(2026, 12, 15),
      updatedAt: DateTime.utc(2026, 12, 15, 1),
    );
    final fork = Memo(
      id: 'fork',
      content: '(충돌 사본)\n내 글',
      createdAt: DateTime.utc(2026, 12, 15, 3),
      updatedAt: DateTime.utc(2026, 12, 15, 3),
    );
    final next = replaceMemoInList([opened], fork);
    expect(next.map((memo) => memo.id), ['a', 'fork']);
  });
}

class _Desk {
  _Desk(this.store, this.rows, this.puts);

  final WebMemoStore store;
  final Map<String, Map<String, dynamic>> rows;
  final List<Map<String, dynamic>> puts;
}
