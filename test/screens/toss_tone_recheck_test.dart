import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simple_memo_app/main.dart';
import 'package:simple_memo_app/models/memo.dart';
import 'package:simple_memo_app/screens/memo_edit_screen.dart';
import 'package:simple_memo_app/screens/memo_list_screen.dart';
import 'package:simple_memo_app/screens/splash_screen.dart';
import 'package:simple_memo_app/services/settings_service.dart';
import 'package:simple_memo_app/utils/app_palette.dart';
import 'package:simple_memo_app/widgets/toss_surface_card.dart';

/// T-261204-033 — 잘린 출시 앱 점검 [8] 토스 톤 다시 보기.
/// - 기본 부품(대화창 단추·진행 표시)이 시드로 계산한 색을 썼다.
///   라이트는 아이콘 보라 #7C5CFF 보다 어두운 보라, 다크는 대종님이 고른 크림 대신 다른 노랑.
///   → 테마의 primary 를 앱 강조색으로 맞춘다.
/// - 기본 대화창(메모 삭제·읽기 실패·뜻 검색 모델)이 휴지통·백업 대화창과 달리
///   기본 보랏빛 면이었다 → 테마 대화창을 토스 면(한 단 뜬 면·모서리 16)으로.
/// - 메모 목록 밀어서 삭제 바탕이 다른 빨강(#B3261E)이었다 → 삭제색(#E5534B) 하나로.
/// - 편집 화면에 강조색을 꽉 채운 단추가 둘(「저장」·사진 추가)이었다 → 「저장」 하나만.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    SettingsService.instance.resetForTesting();
  });

  const cases = <(String, ThemeMode, Brightness, AppPalette)>[
    ('라이트(크림)', ThemeMode.light, Brightness.light, AppPalette.light),
    ('시스템 + 기기 라이트(보라)', ThemeMode.system, Brightness.light,
        AppPalette.purpleLight),
    ('다크(크림 포인트)', ThemeMode.dark, Brightness.dark, AppPalette.dark),
  ];

  Future<ThemeData> appTheme(
    WidgetTester tester,
    ThemeMode mode,
    Brightness device,
  ) async {
    tester.binding.platformDispatcher.platformBrightnessTestValue = device;
    addTearDown(
      tester.binding.platformDispatcher.clearPlatformBrightnessTestValue,
    );
    SettingsService.instance.themeMode.value = mode;
    await tester.pumpWidget(const MemoApp());
    return Theme.of(tester.element(find.byType(SplashScreen)));
  }

  for (final (name, mode, device, palette) in cases) {
    testWidgets('$name — 기본 부품 강조색 = 앱 강조색, 대화창 = 토스 면', (tester) async {
      final theme = await appTheme(tester, mode, device);

      expect(theme.colorScheme.primary, palette.accent);
      expect(theme.colorScheme.onPrimary, palette.onAccent);

      final dialog = theme.dialogTheme;
      expect(dialog.backgroundColor, palette.elevatedSurface);
      expect(
        dialog.shape,
        RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(TossSurfaceCard.radius),
        ),
      );
      expect(dialog.titleTextStyle?.color, palette.textPrimary);
      expect(dialog.contentTextStyle?.color, palette.textSecondary);
      expect(dialog.titleTextStyle?.fontFamily, 'Pretendard');
    });

    testWidgets('$name — 기본 대화창을 그리면 면·단추가 앱 색이다', (tester) async {
      final theme = await appTheme(tester, mode, device);

      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('제목'),
                      content: const Text('내용'),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('닫기'),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('확인'),
                        ),
                      ],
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

      final surface = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(surface.color, palette.elevatedSurface);
      expect(
        DefaultTextStyle.of(tester.element(find.text('제목'))).style.color,
        palette.textPrimary,
      );
      expect(
        DefaultTextStyle.of(tester.element(find.text('닫기'))).style.color,
        palette.accent,
      );
      final filled = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(FilledButton),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(filled.color, palette.accent);
      expect(
        DefaultTextStyle.of(tester.element(find.text('확인'))).style.color,
        palette.onAccent,
      );
    });
  }

  testWidgets('메모를 왼쪽으로 밀면 삭제 바탕이 앱 삭제색 하나다', (tester) async {
    final t = DateTime.now().subtract(const Duration(days: 1));
    SharedPreferences.setMockInitialValues({
      'memos': Memo.encodeList([
        Memo(id: 'a', content: '밀어서 지울 메모', createdAt: t, updatedAt: t),
      ]),
    });
    await tester.pumpWidget(const MaterialApp(home: MemoListScreen()));
    await tester.pumpAndSettle();

    await tester.drag(find.text('밀어서 지울 메모'), const Offset(-90, 0));
    await tester.pumpAndSettle();

    final deleteIcon = find.byIcon(Icons.delete);
    expect(deleteIcon, findsOneWidget);
    final background = tester.widget<Container>(
      find.ancestor(of: deleteIcon, matching: find.byType(Container)).first,
    );
    expect(background.color, AppPalette.light.danger);
    expect(
      find.byWidgetPredicate(
        (w) => w is Container && w.color == const Color(0xFFB3261E),
      ),
      findsNothing,
    );
  });

  testWidgets('편집 화면에서 강조색을 꽉 채운 단추는 「저장」 하나다', (tester) async {
    final t = DateTime(2026, 12, 4, 9);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ko'),
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const [Locale('ko'), Locale('en')],
        home: MemoEditScreen(
          memo: Memo(id: 'm1', content: '장보기', createdAt: t, updatedAt: t),
          onSave: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    const palette = AppPalette.light;
    final fab = tester.widget<FloatingActionButton>(
      find.byType(FloatingActionButton),
    );
    expect(fab.backgroundColor, palette.elevatedSurface);
    expect(fab.foregroundColor, palette.accent);

    final save = tester.widget<Container>(
      find.byKey(const ValueKey('memo-edit-save')),
    );
    expect((save.decoration as BoxDecoration).color, palette.accent);
  });
}
