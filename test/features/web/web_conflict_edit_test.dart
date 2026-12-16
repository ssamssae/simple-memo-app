import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:simple_memo_app/features/web/services/web_memo_store.dart';
import 'package:simple_memo_app/l10n/app_strings.dart';
import 'package:simple_memo_app/models/memo.dart';
import 'package:simple_memo_app/screens/memo_edit_screen.dart';
import 'package:simple_memo_app/services/memo_storage.dart';

/// T-261215-176 수정 라운드 1·2.
/// 흉내 서버는 base 글자를 비교하고, 409 면 updatedAt 이 다른 서버 메모를 돌려준다.
Completer<void>? editSaveGate;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final strings = AppStrings.fromCode('ko');
  final delay = MemoEditScreen.autoSaveDelay;

  setUp(() {
    MemoEditScreen.debugListenForWebRewrite = true;
    MemoStorage.webRewrite.value = null;
  });

  tearDown(() {
    editSaveGate = null;
    MemoEditScreen.debugListenForWebRewrite = false;
    MemoStorage.webRewrite.value = null;
  });

  testWidgets('충돌 뒤 편집 취소는 다른 기기 글을 덮지 않는다', (tester) async {
    final desk = await _Desk.open();
    await _pumpEditor(tester, memo: desk.original, onSave: desk.onSave);

    desk.replaceServer(
      content: '다른 기기 글',
      updatedAt: '2026-12-15T02:00:00.000Z',
    );
    await tester.enterText(find.byType(TextField), '내 글');
    await tester.pump(delay);
    await desk.idle();
    await tester.pump();

    await tester.tap(find.text(strings.cancel));
    await tester.pumpAndSettle();
    expect(find.text(strings.discardConfirmTitle), findsOneWidget);
    await tester.tap(find.text(strings.cancel).last);
    await tester.pumpAndSettle();
    await desk.idle();

    expect(desk.contentOf('a'), '다른 기기 글');
    expect(desk.forkContent(), startsWith(WebMemoStore.conflictMarker));
  });

  testWidgets('충돌 뒤 글을 지우고 나가도 다른 기기 글을 덮지 않고 사본도 남긴다', (tester) async {
    final desk = await _Desk.open();
    await _pumpEditor(tester, memo: desk.original, onSave: desk.onSave);

    desk.replaceServer(
      content: '다른 기기 글',
      updatedAt: '2026-12-15T02:00:00.000Z',
    );
    await tester.enterText(find.byType(TextField), '내 글');
    await tester.pump(delay);
    await desk.idle();
    await tester.pump();

    await tester.enterText(find.byType(TextField), '');
    await tester.pump();
    await tester.tap(find.byTooltip(strings.back));
    await tester.pumpAndSettle();
    await desk.idle();

    expect(desk.contentOf('a'), '다른 기기 글');
    expect(desk.forkContent(), startsWith(WebMemoStore.conflictMarker));
  });

  testWidgets('충돌 뒤 이어 쓰면 충돌 사본 표시가 서버에 남는다', (tester) async {
    final desk = await _Desk.open();
    await _pumpEditor(tester, memo: desk.original, onSave: desk.onSave);

    desk.replaceServer(
      content: '다른 기기 글',
      updatedAt: '2026-12-15T02:00:00.000Z',
    );
    await tester.enterText(find.byType(TextField), '내 글');
    await tester.pump(delay);
    await desk.idle();
    await tester.pump();

    final field = tester.widget<TextField>(find.byType(TextField));
    final marked = field.controller!;
    expect(marked.text, startsWith(WebMemoStore.conflictMarker));
    expect(marked.selection.extentOffset, marked.text.length);

    final next = '${field.controller!.text} 더';
    field.controller!.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
    await tester.pump(delay);
    await desk.idle();

    final fork = desk.forkContent();
    expect(fork, startsWith(WebMemoStore.conflictMarker));
    expect(fork, contains('내 글 더'));
  });

  testWidgets('충돌 저장이 오가는 동안 친 글자는 저장 뒤 서버에 남는다', (tester) async {
    final desk = await _Desk.open();
    await _pumpEditor(tester, memo: desk.original, onSave: desk.onSave);
    desk.replaceServer(
      content: '다른 기기 글',
      updatedAt: '2026-12-15T02:00:00.000Z',
    );
    editSaveGate = Completer<void>();
    await tester.enterText(find.byType(TextField), '내 글');
    await tester.pump(delay);
    await tester.enterText(find.byType(TextField), '내 글 이어서 친 글자');
    await tester.pump(const Duration(milliseconds: 200));
    editSaveGate!.complete();
    editSaveGate = null;
    await desk.idle();
    await tester.pump();
    await tester.pump(delay);
    await desk.idle();
    await tester.tap(find.text(strings.save));
    await tester.pumpAndSettle();
    await desk.idle();
    expect(desk.forkContent(), contains('이어서 친 글자'));
  });
}

Future<void> _pumpEditor(
  WidgetTester tester, {
  required Memo memo,
  required ValueChanged<Memo> onSave,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => Navigator.push<void>(
                context,
                MaterialPageRoute(
                  builder: (_) => MemoEditScreen(memo: memo, onSave: onSave),
                ),
              ),
              child: const Text('열기'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('열기'));
  await tester.pumpAndSettle();
}

class _Desk {
  _Desk({required this.store, required this.original, required this.rows});

  final WebMemoStore store;
  final Memo original;
  final Map<String, Map<String, dynamic>> rows;
  var memos = <Memo>[];
  var _epoch = 0;
  Future<void>? _tail;

  static Future<_Desk> open() async {
    final rows = <String, Map<String, dynamic>>{
      'a': {
        'memo': {
          'id': 'a',
          'content': '원본',
          'isFavorite': false,
          'createdAt': '2026-12-15T00:00:00.000Z',
          'updatedAt': '2026-12-15T01:00:00.000Z',
        },
        'sortIndex': 1.0,
      },
    };
    late final _Desk desk;
    final store = WebMemoStore(
      origin: Uri.parse('http://memo.test'),
      hooks: WebMemoHooks(
        rewrite: (rewrite) => MemoStorage.webRewrite.value = rewrite,
        listChanged: () => desk._epoch++,
      ),
      client: MockClient((request) async {
        http.Response respond(Object body, int status) => http.Response(
          jsonEncode(body),
          status,
          headers: const {'content-type': 'application/json; charset=utf-8'},
        );
        if (request.method == 'GET') {
          return respond({'memos': rows.values.toList()}, 200);
        }
        if (editSaveGate != null) await editSaveGate!.future;
        if (request.method != 'PUT') {
          return respond({'error': 'unsupported'}, 500);
        }
        final id = request.url.pathSegments.last;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final memo = Map<String, dynamic>.from(body['memo'] as Map);
        final base = body['baseUpdatedAt'];
        final stored = rows[id];
        final storedUpdated = stored == null
            ? null
            : (stored['memo'] as Map)['updatedAt'];
        final ok = base == null ? stored == null : storedUpdated == base;
        if (!ok) {
          if (stored == null) return respond({'error': 'conflict'}, 409);
          return respond(stored, 409);
        }
        rows[id] = {'memo': memo, 'sortIndex': body['sortIndex']};
        return respond(rows[id]!, 200);
      }),
    );
    desk = _Desk(
      store: store,
      original: (await store.loadMemos()).single,
      rows: rows,
    );
    desk.memos = [desk.original];
    return desk;
  }

  void onSave(Memo updated) {
    final byUpdated = memos.indexWhere((memo) => memo.id == updated.id);
    final opened = byUpdated == -1
        ? memos.indexWhere((memo) => memo.id == original.id)
        : -1;
    if (byUpdated == -1 && opened == -1) return;
    memos[byUpdated != -1 ? byUpdated : opened] = updated;
    _tail = _persist();
  }

  void replaceServer({required String content, required String updatedAt}) {
    final memo = Map<String, dynamic>.from(rows['a']!['memo'] as Map);
    memo['content'] = content;
    memo['updatedAt'] = updatedAt;
    rows['a'] = {'memo': memo, 'sortIndex': rows['a']!['sortIndex']};
  }

  String contentOf(String id) =>
      (rows[id]!['memo'] as Map)['content'] as String;

  String? forkContent() {
    final ids = rows.keys.where((id) => id != 'a').toList();
    if (ids.length != 1) return null;
    return contentOf(ids.single);
  }

  Future<void> idle() async {
    while (_tail != null) {
      final pending = _tail;
      _tail = null;
      await pending;
    }
  }

  Future<void> _persist() async {
    final before = _epoch;
    await store.saveMemos(List<Memo>.from(memos));
    if (_epoch != before) memos = await store.loadMemos();
  }
}
