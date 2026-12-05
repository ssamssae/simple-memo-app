import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simple_memo_app/l10n/app_strings.dart';
import 'package:simple_memo_app/screens/memo_edit_screen.dart';
import 'package:simple_memo_app/screens/memo_list_screen.dart';
import 'package:simple_memo_app/services/app_review_service.dart';
import 'package:simple_memo_app/services/memo_storage.dart';
import 'package:simple_memo_app/services/settings_service.dart';

/// T-261206-028 — 앱 평가 요청은 새 메모를 쓰는 도중이 아니라 편집 화면을 닫은 뒤에 한다.
/// 쓰는 도중 자동 저장(T-261202-105)의 첫 저장을 「메모 저장」으로 세면 손님이 글을 쓰는
/// 중에 평가 창이 떠 흐름을 끊는다. 새 메모 하나는 닫을 때 한 번만 센다.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final strings = AppStrings.fromCode('ko');
  final delay = MemoEditScreen.autoSaveDelay;
  const countKey = 'memo_save_count_for_review';
  const threshold = SettingsService.reviewPromptMemoSaveThreshold;

  late int reviewRequests;
  late GlobalKey<MemoListScreenState> listKey;

  setUp(() {
    reviewRequests = 0;
    listKey = GlobalKey<MemoListScreenState>();
    // 새 메모 하나만 더 세어지면 평가 요청이 나가는 값으로 맞춘다.
    SharedPreferences.setMockInitialValues({countKey: threshold - 1});
  });

  Future<int> reviewSaveCount() async =>
      (await SharedPreferences.getInstance()).getInt(countKey) ?? 0;

  Future<void> openNewMemo(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MemoListScreen(
          key: listKey,
          requestReviewPrompt: () async {
            reviewRequests++;
            return AppReviewPromptResult.requested;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    // 바텀바 「새메모」와 같은 길(HomeShell → startNewMemo).
    unawaited(listKey.currentState!.startNewMemo());
    await tester.pumpAndSettle();
    expect(find.byType(MemoEditScreen), findsOneWidget);
  }

  testWidgets('새 메모를 쓰는 도중(첫 자동 저장 뒤)에는 평가 요청을 하지 않는다', (tester) async {
    await openNewMemo(tester);

    await tester.enterText(find.byType(TextField), '쓰는 중인 새 메모');
    await tester.pump(delay);
    await tester.pumpAndSettle();

    // 자동 저장은 그대로 된다 — 새 메모가 저장소에 들어갔다.
    final stored = await MemoStorage.loadMemos();
    expect(stored.map((m) => m.content), ['쓰는 중인 새 메모']);
    // 편집 화면이 아직 떠 있고, 평가 요청도 세기도 없다.
    expect(find.byType(MemoEditScreen), findsOneWidget);
    expect(reviewRequests, 0);
    expect(await reviewSaveCount(), threshold - 1);
  });

  testWidgets('편집 화면을 닫아 새 메모가 남으면 평가 요청을 한 번 한다', (tester) async {
    await openNewMemo(tester);

    // 쓰는 도중 자동 저장이 두 번 일어나도 같은 새 메모 하나다.
    await tester.enterText(find.byType(TextField), '남길 새 메모');
    await tester.pump(delay);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '남길 새 메모\n둘째 줄');
    await tester.pump(delay);
    await tester.pumpAndSettle();
    expect(reviewRequests, 0);

    await tester.tap(find.byTooltip(strings.back));
    await tester.pumpAndSettle();

    expect(find.byType(MemoEditScreen), findsNothing);
    final stored = await MemoStorage.loadMemos();
    expect(stored.map((m) => m.content), ['남길 새 메모\n둘째 줄']);
    expect(reviewRequests, 1);
    // 새 메모 하나 = 한 번 센다.
    expect(await reviewSaveCount(), threshold);
  });

  testWidgets('새 메모를 다 지우고 나가면 평가 요청도 세기도 없다', (tester) async {
    await openNewMemo(tester);

    await tester.enterText(find.byType(TextField), '지울 새 메모');
    await tester.pump(delay);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '');
    await tester.tap(find.byTooltip(strings.back));
    await tester.pumpAndSettle();

    expect(find.byType(MemoEditScreen), findsNothing);
    // 자동 저장해 둔 새 메모는 거둬졌다.
    expect(await MemoStorage.loadMemos(), isEmpty);
    expect(reviewRequests, 0);
    expect(await reviewSaveCount(), threshold - 1);
  });
}
