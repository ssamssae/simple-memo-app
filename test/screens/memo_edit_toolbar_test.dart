import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simple_memo_app/l10n/app_strings.dart';
import 'package:simple_memo_app/models/memo.dart';
import 'package:simple_memo_app/screens/memo_edit_screen.dart';

/// T-261203-143 — 출시 앱 점검: 편집 화면 위 막대와 글자 메뉴.
/// - 글자를 길게 눌러 뜨는 메뉴에 영어 「Select All」이 박혀 있었다 → 「전체선택」.
/// - 「뒤로」·「저장」 글자 단추가 똑같이 저장하고 닫았다 → 「뒤로」는 화살표 아이콘, 「저장」만 글자 단추.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final strings = AppStrings.fromCode('ko');
  final t = DateTime(2026, 12, 3, 9);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<void> pumpEditor(
    WidgetTester tester, {
    Memo? memo,
    ValueChanged<Memo>? onSave,
  }) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('ko'),
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const [Locale('ko'), Locale('en')],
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
    ));
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
  }

  testWidgets('글자를 길게 누른 메뉴에 영어 「Select All」이 없다 (한국어 메뉴)',
      (tester) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    // 메뉴는 클립보드 상태를 안 뒤에 그린다 — 붙여넣을 글이 있다고 답한다.
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.hasStrings') {
        return <String, dynamic>{'value': true};
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    await pumpEditor(
      tester,
      memo: Memo(id: 'm1', content: '장보기 우유 계란', createdAt: t, updatedAt: t),
      onSave: (_) {},
    );

    final state = tester.state<EditableTextState>(
      find.byType(EditableText).first,
    );
    state.renderEditable.selectWordsInRange(
      from: Offset.zero,
      cause: SelectionChangedCause.longPress,
    );
    expect(state.showToolbar(), isTrue);
    await tester.pumpAndSettle();

    // 안드로이드(그리고 iOS 기본 메뉴를 못 쓰는 기기)의 메뉴는 한국어로 뜬다.
    expect(find.text('복사'), findsOneWidget);
    expect(find.text('붙여넣기'), findsOneWidget);
    expect(find.text('Select All'), findsNothing);
    expect(find.text('Copy'), findsNothing);
  });

  testWidgets('위 막대: 「뒤로」는 화살표 아이콘, 글자 단추는 「저장」 하나', (tester) async {
    await pumpEditor(
      tester,
      memo: Memo(id: 'm1', content: '장보기', createdAt: t, updatedAt: t),
      onSave: (_) {},
    );

    expect(find.text(strings.back), findsNothing);
    expect(find.byTooltip(strings.back), findsOneWidget);
    expect(find.byIcon(Icons.arrow_back_ios_new_rounded), findsOneWidget);
    expect(find.text(strings.save), findsOneWidget);
    // 꽉 찬 「저장」 단추는 위 막대 높이로 늘어나지 않고 단추 크기로 선다.
    final saveSize = tester.getSize(find.byKey(const ValueKey('memo-edit-save')));
    expect(saveSize.height, inInclusiveRange(34, 40));
  });

  testWidgets('「저장」의 누르는 영역은 48 이상이고, 보이는 단추 바로 위를 눌러도 저장이 동작한다',
      (tester) async {
    final saved = <Memo>[];
    await pumpEditor(tester, onSave: saved.add);

    final hitRect =
        tester.getRect(find.byKey(const ValueKey('memo-edit-save-hit')));
    final buttonRect =
        tester.getRect(find.byKey(const ValueKey('memo-edit-save')));
    expect(hitRect.height, greaterThanOrEqualTo(48));
    // 보이는 단추는 그대로 작다 — 누르는 영역만 위 막대 높이로 넓다.
    expect(buttonRect.height, inInclusiveRange(34, 40));
    expect(hitRect.top, lessThan(buttonRect.top));

    // 보이는 단추 위쪽 4px 빈 곳을 누른다 → 빈 새 메모라 「내용을 입력」 안내가 떠야 한다.
    await tester.tapAt(Offset(buttonRect.center.dx, buttonRect.top - 4));
    await tester.pump();

    expect(find.text(strings.enterContent), findsOneWidget);
    expect(find.byType(MemoEditScreen), findsOneWidget);
    expect(saved, isEmpty);
  });

  testWidgets('화살표 「뒤로」는 고친 내용을 저장하고 닫는다', (tester) async {
    final saved = <Memo>[];
    await pumpEditor(
      tester,
      memo: Memo(id: 'm1', content: '장보기', createdAt: t, updatedAt: t),
      onSave: saved.add,
    );

    await tester.enterText(find.byType(TextField), '장보기\n우유');
    await tester.tap(find.byTooltip(strings.back));
    await tester.pumpAndSettle();

    expect(find.byType(MemoEditScreen), findsNothing);
    expect(saved, isNotEmpty);
    expect(saved.last.id, 'm1');
    expect(saved.last.content, '장보기\n우유');
  });

  testWidgets('빈 새 메모에서 「저장」을 누르면 안내만 띄우고 닫지 않는다', (tester) async {
    final saved = <Memo>[];
    await pumpEditor(tester, onSave: saved.add);

    await tester.tap(find.text(strings.save));
    await tester.pump();

    expect(find.text(strings.enterContent), findsOneWidget);
    expect(find.byType(MemoEditScreen), findsOneWidget);
    expect(saved, isEmpty);
  });
}
