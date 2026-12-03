import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_memo_app/l10n/app_strings.dart';
import 'package:simple_memo_app/models/memo.dart';
import 'package:simple_memo_app/screens/memo_edit_screen.dart';

/// T-261202-105 — 쓰는 도중에도 메모를 잃지 않는다.
/// 글을 쓰다 1.5초 쉬면 자동 저장하고, 앱이 뒤로 갈 때(inactive/paused 등) 바로 저장한다.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final strings = AppStrings.fromCode('ko');
  final t = DateTime(2026, 12, 1, 9);
  final delay = MemoEditScreen.autoSaveDelay;

  Memo memo(String content) =>
      Memo(id: 'm1', content: content, createdAt: t, updatedAt: t);

  Future<void> pumpEditor(
    WidgetTester tester, {
    Memo? memo,
    required ValueChanged<Memo> onSave,
    ValueChanged<String>? onDiscardNew,
  }) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => Navigator.push<void>(
                context,
                MaterialPageRoute(
                  builder: (_) => MemoEditScreen(
                    memo: memo,
                    onSave: onSave,
                    onDiscardNew: onDiscardNew,
                  ),
                ),
              ),
              child: const Text('열기'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
  }

  // Flutter 는 앱 상태를 한 칸씩만 옮기게 막는다
  // (resumed ↔ inactive ↔ hidden ↔ paused → detached, detached → resumed).
  // 그래서 지금 상태에서 목표 상태까지 차례로 밟는다.
  const order = <AppLifecycleState>[
    AppLifecycleState.resumed,
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.detached,
  ];

  void walkLifecycle(WidgetsBinding binding, AppLifecycleState target) {
    var current = binding.lifecycleState ?? AppLifecycleState.resumed;
    if (current == target) return;
    if (current == AppLifecycleState.detached) {
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      current = AppLifecycleState.resumed;
      if (current == target) return;
    }
    final from = order.indexOf(current);
    final to = order.indexOf(target);
    final step = to > from ? 1 : -1;
    for (var i = from + step; step > 0 ? i <= to : i >= to; i += step) {
      binding.handleAppLifecycleStateChanged(order[i]);
    }
  }

  void setLifecycle(WidgetTester tester, AppLifecycleState state) =>
      walkLifecycle(tester.binding, state);

  tearDown(() {
    walkLifecycle(TestWidgetsFlutterBinding.instance, AppLifecycleState.resumed);
  });

  testWidgets('글을 쓰다 1.5초 쉬면 저장한다 — 쉬기 전에는 저장하지 않는다', (tester) async {
    final saved = <Memo>[];
    await pumpEditor(tester, memo: memo('장보기'), onSave: saved.add);

    await tester.enterText(find.byType(TextField), '장보기\n우유');
    await tester.pump(delay - const Duration(milliseconds: 100));
    expect(saved, isEmpty);

    // 계속 쓰면 기다림이 처음부터 다시 시작된다.
    await tester.enterText(find.byType(TextField), '장보기\n우유\n계란');
    await tester.pump(delay - const Duration(milliseconds: 100));
    expect(saved, isEmpty);

    await tester.pump(const Duration(milliseconds: 200));
    expect(saved, hasLength(1));
    expect(saved.single.id, 'm1');
    expect(saved.single.content, '장보기\n우유\n계란');

    // 저장한 뒤 그대로 나가면 같은 내용을 또 쓰지 않는다.
    await tester.tap(find.byTooltip(strings.back));
    await tester.pumpAndSettle();
    expect(saved, hasLength(1));
  });

  testWidgets('새 메모는 자동 저장이 여러 번 일어나도 같은 메모(같은 id)다', (tester) async {
    final saved = <Memo>[];
    await pumpEditor(tester, onSave: saved.add);

    await tester.enterText(find.byType(TextField), '첫 줄');
    await tester.pump(delay);
    await tester.enterText(find.byType(TextField), '첫 줄\n둘째 줄');
    await tester.pump(delay);
    await tester.tap(find.text(strings.save));
    await tester.pumpAndSettle();

    expect(saved.map((m) => m.content), ['첫 줄', '첫 줄\n둘째 줄']);
    expect(saved.map((m) => m.id).toSet(), hasLength(1));
  });

  testWidgets('새 메모를 시스템 뒤로가기로 나가는 도중 앱이 뒤로 가도 메모는 하나다', (tester) async {
    // 아테나 검수 12/02 재현: 1.5초 전 시스템 뒤로가기 → 0.3초 안에 홈으로 → 같은 메모 2개.
    final saved = <Memo>[];
    await pumpEditor(tester, onSave: saved.add);

    await tester.enterText(find.byType(TextField), '급한 메모');
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 100));
    setLifecycle(tester, AppLifecycleState.paused);
    await tester.pumpAndSettle();

    expect(saved.map((m) => m.content), ['급한 메모']);
    expect(saved.map((m) => m.id).toSet(), hasLength(1));
  });

  for (final state in [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.detached,
  ]) {
    testWidgets('앱이 ${state.name} 이 되면 기다리지 않고 바로 저장한다', (tester) async {
      final saved = <Memo>[];
      await pumpEditor(tester, memo: memo('장보기'), onSave: saved.add);

      await tester.enterText(find.byType(TextField), '장보기\n우유');
      setLifecycle(tester, state);
      expect(saved, hasLength(1));
      expect(saved.single.content, '장보기\n우유');

      // 이미 저장한 내용을 타이머가 또 쓰지 않는다.
      await tester.pump(delay * 2);
      expect(saved, hasLength(1));
    });
  }

  testWidgets('고치지 않은 메모는 앱이 뒤로 가도 저장하지 않는다(수정 시각 그대로)', (tester) async {
    final saved = <Memo>[];
    await pumpEditor(tester, memo: memo('장보기'), onSave: saved.add);
    setLifecycle(tester, AppLifecycleState.inactive);
    setLifecycle(tester, AppLifecycleState.paused);
    await tester.pump(delay * 2);
    expect(saved, isEmpty);
  });

  testWidgets('빈 새 메모는 자동 저장하지 않는다', (tester) async {
    final saved = <Memo>[];
    await pumpEditor(tester, onSave: saved.add);
    await tester.enterText(find.byType(TextField), '잠');
    await tester.enterText(find.byType(TextField), '');
    await tester.pump(delay * 2);
    setLifecycle(tester, AppLifecycleState.paused);
    expect(saved, isEmpty);
  });

  testWidgets('자동 저장 뒤 「취소」하면 열 때 메모로 되돌린다', (tester) async {
    final saved = <Memo>[];
    final original = memo('장보기');
    await pumpEditor(tester, memo: original, onSave: saved.add);

    await tester.enterText(find.byType(TextField), '장보기\n우유');
    await tester.pump(delay);
    expect(saved.single.content, '장보기\n우유');

    await tester.tap(find.text(strings.cancel));
    await tester.pumpAndSettle();
    expect(find.text(strings.discardConfirmTitle), findsOneWidget);
    await tester.tap(find.text(strings.cancel).last);
    await tester.pumpAndSettle();

    expect(find.byType(MemoEditScreen), findsNothing);
    expect(saved, hasLength(2));
    expect(saved.last.content, '장보기');
    expect(saved.last.updatedAt, t);
  });

  testWidgets('자동 저장된 새 메모를 다 지우고 나가면 그 메모를 거둔다', (tester) async {
    final saved = <Memo>[];
    final discarded = <String>[];
    await pumpEditor(
      tester,
      onSave: saved.add,
      onDiscardNew: discarded.add,
    );

    await tester.enterText(find.byType(TextField), '잠깐 메모');
    await tester.pump(delay);
    expect(saved, hasLength(1));

    await tester.enterText(find.byType(TextField), '');
    await tester.tap(find.byTooltip(strings.back));
    await tester.pumpAndSettle();

    expect(saved, hasLength(1));
    expect(discarded, [saved.single.id]);
  });
}
