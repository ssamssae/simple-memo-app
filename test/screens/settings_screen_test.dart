import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simple_memo_app/screens/settings_screen.dart';
import 'package:simple_memo_app/services/ads_service.dart';
import 'package:simple_memo_app/services/app_review_service.dart';
import 'package:simple_memo_app/services/premium_entitlement.dart';
import 'package:simple_memo_app/services/premium_service.dart';
import 'package:simple_memo_app/services/remove_ads_purchase.dart';
import 'package:simple_memo_app/services/settings_service.dart';
import 'package:simple_memo_app/widgets/toss_segmented_control.dart';
import 'package:simple_memo_app/widgets/toss_surface_card.dart';

/// 광고 제거 구매 시험용 스토어 가짜 (T-261206-017). 결제 결과는 [updates] 로 흘린다.
class _FakeIapStore implements InAppPurchase {
  final updates = StreamController<List<PurchaseDetails>>.broadcast();

  /// 구매 단추를 누르면 스토어가 돌려줄 결과. null 이면 아무것도 안 흘린다.
  PurchaseStatus? buyResult;

  /// 복원 단추를 누르면 스토어가 돌려줄 결과. null 이면 복원할 구매가 없다.
  PurchaseStatus? restoreResult;

  PurchaseDetails _details(PurchaseStatus status) => PurchaseDetails(
    productID: RemoveAdsPurchase.productId,
    verificationData: PurchaseVerificationData(
      localVerificationData: '',
      serverVerificationData: '',
      source: 'test',
    ),
    transactionDate: null,
    status: status,
  );

  @override
  Stream<List<PurchaseDetails>> get purchaseStream => updates.stream;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<ProductDetailsResponse> queryProductDetails(
    Set<String> identifiers,
  ) async => ProductDetailsResponse(
    productDetails: [
      ProductDetails(
        id: RemoveAdsPurchase.productId,
        title: '광고 제거',
        description: '광고 제거',
        price: '₩3,300',
        rawPrice: 3300,
        currencyCode: 'KRW',
      ),
    ],
    notFoundIDs: const [],
  );

  @override
  Future<bool> buyNonConsumable({required PurchaseParam purchaseParam}) async {
    final status = buyResult;
    if (status != null) updates.add([_details(status)]);
    return true;
  }

  @override
  Future<void> completePurchase(PurchaseDetails purchase) async {}

  @override
  Future<void> restorePurchases({String? applicationUserName}) async {
    final status = restoreResult;
    if (status != null) updates.add([_details(status)]);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// 켤 때 스토어 연결이 안 됐다가 나중에 되는 스토어 가짜 (T-261206-035).
class _LateIapStore extends _FakeIapStore {
  bool storeAvailable = false;
  int isAvailableCalls = 0;

  @override
  Future<bool> isAvailable() async {
    isAvailableCalls++;
    return storeAvailable;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const miniLmChannel = MethodChannel('memoyo/minilm');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  Color effectiveTextColor(WidgetTester tester, Finder finder) {
    final text = tester.widget<Text>(finder);
    final inheritedStyle = DefaultTextStyle.of(tester.element(finder)).style;
    return inheritedStyle.merge(text.style).color!;
  }

  double contrastRatio(Color foreground, Color background) {
    final lighter =
        foreground.computeLuminance() > background.computeLuminance()
        ? foreground.computeLuminance()
        : background.computeLuminance();
    final darker = foreground.computeLuminance() > background.computeLuminance()
        ? background.computeLuminance()
        : foreground.computeLuminance();
    return (lighter + 0.05) / (darker + 0.05);
  }

  setUp(() {
    messenger.setMockMethodCallHandler(miniLmChannel, (call) async {
      return switch (call.method) {
        'isSupported' => false,
        'close' => null,
        _ => throw PlatformException(
          code: 'UNEXPECTED_MINILM_TEST_CALL',
          message: call.method,
        ),
      };
    });
    SharedPreferences.setMockInitialValues({});
    SettingsService.instance.resetForTesting();
    SettingsService.instance.onboardingCompleted.value = true;
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(miniLmChannel, null);
    SettingsService.instance.resetForTesting();
    SettingsService.instance.languageCode.value = 'ko';
    SettingsService.instance.onboardingCompleted.value = true;
  });

  testWidgets('설정 화면 글자 크기 슬라이더가 표시값과 저장값을 갱신한다', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));

    expect(find.text('글자 크기'), findsOneWidget);
    expect(find.text('18'), findsOneWidget);

    final slider = tester.widget<Slider>(find.byType(Slider));
    slider.onChanged?.call(20);
    await tester.pump();

    expect(find.text('20'), findsOneWidget);

    slider.onChangeEnd?.call(20);
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble('memo_body_font_size'), 20);
  });

  // T-261102-029: 대종님 「기본값 버튼 하나로 처음 값으로 돌아갈 수 있도록」.
  testWidgets('글자 크기 기본값 버튼이 처음 값 18sp 로 되돌리고 저장한다', (tester) async {
    await SettingsService.instance.setBodyFontSize(22);
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    expect(find.text('22'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, '기본값'));
    await tester.pumpAndSettle();

    expect(find.text('18'), findsOneWidget);
    expect(tester.widget<Slider>(find.byType(Slider)).value, 18);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble('memo_body_font_size'), 18);
  });

  // T-261103-001: 대종님 「설정페이지도 토스톤이긴 한데 메모 나열된것처럼 간격이 있으면 좋겠어」.
  testWidgets('설정 항목은 메모 목록처럼 칸마다 따로 떨어져 있다', (tester) async {
    tester.view.physicalSize = const Size(420, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    await tester.pumpAndSettle();

    Element cardOf(String label) => tester.element(
      find.ancestor(
        of: find.text(label),
        matching: find.byType(TossSurfaceCard),
      ),
    );
    for (final pair in const [
      ['글자 크기', '테마'],
      ['앱 평가하기', '피드백 보내기'],
      ['광고 제거', '구매 복원'],
      ['백업 & 복원', '휴지통'],
      ['언어', '이용약관'],
      ['이용약관', '개인정보처리방침'],
    ]) {
      expect(
        cardOf(pair[0]),
        isNot(same(cardOf(pair[1]))),
        reason: '${pair[0]} 와 ${pair[1]} 가 한 카드에 붙어 있다',
      );
    }
  });

  testWidgets('이미 기본값이면 글자 크기 기본값 버튼은 눌리지 않는다', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    expect(find.text('18'), findsOneWidget);

    final button = tester.widget<TextButton>(
      find.widgetWithText(TextButton, '기본값'),
    );
    expect(button.onPressed, isNull);
  });

  // T-261102-030: 「기본값 22sp」 로 붙어 읽히면 기본값이 22sp 인 것처럼 보인다(대종님 11/02).
  // 오른쪽 위에는 기본값 버튼만 두고, 현재 크기는 그 아래 줄에 둔다.
  testWidgets('현재 글자 크기 표시는 기본값 버튼과 같은 줄이 아니라 그 아래에 있다', (tester) async {
    await SettingsService.instance.setBodyFontSize(22);
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));

    final button = tester.getRect(find.widgetWithText(TextButton, '기본값'));
    final size = tester.getRect(find.text('22'));
    expect(size.top, greaterThanOrEqualTo(button.bottom - 1));
    expect(size.right, greaterThan(button.left));
  });

  // ★계약이 두 번 뒤집힌 자리다. 이력을 남겨 둔다 — 다음 사람이 방향을 헷갈리지 않게.
  //   ① 원래: 「미지원 기기는 Gemini 폴백을 표시한다」 = 타일 ★보인다.
  //      말로찾기가 잠겨 검색 UI 가 없는데 설정만 124MB 다운로드를 권하던 버그를
  //      계약으로 굳혀둔 자리였다.
  //   ② T-260805-145: 잠금과 맞춰 타일 ★없다 로 반전.
  //   ③ T-260806-022: 유료 폴백을 걷어내 말로찾기를 열었다. 기능을 쓸 수 있으니
  //      모델 설치를 권하는 게 맞다 ⇒ 다시 ★보인다.
  //   ④ T-261103-001(지금): 대종님 「뜻으로 찾기 오프보딩해줘」로 기능을 닫았다 ⇒ 받지 않은
  //      기기에는 ★없다. 받아 둔 기기에서는 앱이 시작할 때 모델을 지우고, 지우기 전에는
  //      삭제 문으로만 남는다(semantic_search_exposure_test (e)(f)).
  //   폴백 소제목 자체를 재는 축은 타일 단위 테스트에 있다
  //   (test/widgets/mini_lm_model_settings_tile_test.dart).
  testWidgets('뜻으로 찾기를 닫은 기본 플래그에서는 받지 않은 기기 설정에 모델 타일이 없다', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    await tester.pumpAndSettle();

    // ★대조군 — 화면이 실제로 떴는지 먼저 증명한다.
    expect(
      find.text('글자 크기'),
      findsOneWidget,
      reason: '설정 화면이 안 떴다 — 아래 판정이 무의미해진다',
    );

    expect(
      find.byKey(const Key('minilm-model-tile')),
      findsNothing,
      reason: '뺀 기능을 위해 124MB 모델을 받으라고 권한다',
    );
  });

  // T-261103-005: 대종님 「시스템 라이트 다크 버튼 모양 토스톤 아닌거같아」.
  testWidgets('테마 선택은 토스 분절 버튼이다 — 머티리얼 테두리 버튼이 아니다', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    await tester.pumpAndSettle();
    expect(find.byType(SegmentedButton<ThemeMode>), findsNothing);
    expect(find.byType(TossSegmentedControl<ThemeMode>), findsOneWidget);
  });

  testWidgets('설정 화면 테마 선택이 표시값과 저장값을 갱신한다', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));

    expect(find.text('테마'), findsOneWidget);
    expect(find.text('시스템'), findsOneWidget);
    expect(find.text('라이트'), findsOneWidget);
    expect(find.text('다크'), findsOneWidget);
    expect(SettingsService.instance.themeMode.value, ThemeMode.light);

    await tester.tap(find.text('다크'));
    await tester.pumpAndSettle();

    expect(SettingsService.instance.themeMode.value, ThemeMode.dark);

    await tester.tap(find.text('라이트'));
    await tester.pumpAndSettle();

    expect(SettingsService.instance.themeMode.value, ThemeMode.light);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('theme_mode'), 'light');
  });

  testWidgets('iPad 820x1180 시스템 라이트에서 설정 주요 텍스트가 배경과 충분히 대비된다', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1640, 2360);
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

    const background = Color(0xFFF8F8FA);
    await tester.pumpWidget(
      MaterialApp(
        themeMode: ThemeMode.system,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF7C5CFF),
            brightness: Brightness.light,
          ),
          scaffoldBackgroundColor: background,
          useMaterial3: true,
        ),
        darkTheme: ThemeData.dark(useMaterial3: true),
        home: const SettingsScreen(embedded: true),
      ),
    );

    expect(tester.takeException(), isNull);
    for (final label in <String>[
      '글자 크기',
      '테마',
      '앱 평가하기',
      '피드백 보내기',
      // '메모요 프리미엄' 은 뺐다 — T-260804-090 으로 구독 판매를 접어서 ★비구독자에게는
      // 이 칸이 아예 렌더되지 않는다(이 테스트는 비구독 상태로 돈다). 구독중인 사람에게
      // 뜨는 상태 칸은 아래 별도 테스트가 지킨다.
      '광고 제거',
      '구매 복원',
    ]) {
      final finder = find.text(label);
      expect(finder, findsOneWidget);
      final ratio = contrastRatio(
        effectiveTextColor(tester, finder),
        background,
      );
      expect(
        ratio,
        greaterThanOrEqualTo(4.5),
        reason: '$label 대비율 ${ratio.toStringAsFixed(2)}:1',
      );
    }
  });

  testWidgets('설정 화면의 앱 평가하기 버튼이 스토어 리뷰 listing 콜백을 호출한다', (tester) async {
    var openCount = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: SettingsScreen(
          openReviewListing: () async {
            openCount++;
            return AppReviewListingResult.opened;
          },
        ),
      ),
    );

    expect(find.text('설정'), findsOneWidget);
    expect(find.text('앱 평가하기'), findsOneWidget);

    await tester.tap(find.text('앱 평가하기'));
    await tester.pumpAndSettle();

    expect(openCount, 1);
  });

  testWidgets('스토어 리뷰 listing 열기 실패 시 조용한 SnackBar를 표시한다', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SettingsScreen(
          openReviewListing: () async => AppReviewListingResult.unavailable,
        ),
      ),
    );

    await tester.tap(find.text('앱 평가하기'));
    await tester.pump();

    expect(find.text('스토어를 열 수 없습니다'), findsOneWidget);
  });

  testWidgets('언어 메뉴에서 English 선택 시 설정 화면 문구가 영어로 바뀌고 저장된다', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));

    await tester.scrollUntilVisible(
      find.text('언어'),
      160,
      scrollable: find.byType(Scrollable),
    );
    await tester.pumpAndSettle();
    expect(find.text('언어'), findsOneWidget);
    await tester.tap(find.text('언어'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();

    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Language'), findsOneWidget);
    expect(find.text('Help & FAQ'), findsOneWidget);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('app_language'), 'en');
  });

  testWidgets('설정 화면의 도움말/FAQ 항목이 Help 화면으로 이동한다', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));

    await tester.scrollUntilVisible(
      find.text('도움말 / FAQ'),
      160,
      scrollable: find.byType(Scrollable),
    );
    await tester.pumpAndSettle();
    expect(find.text('도움말 / FAQ'), findsOneWidget);
    await tester.tap(find.text('도움말 / FAQ'));
    await tester.pumpAndSettle();

    expect(find.text('도움말 / FAQ'), findsWidgets);
    expect(find.textContaining('메모는 어디에 저장되나요'), findsOneWidget);
  });

  // ★두 번 뒤집힌 테스트 — ①「구독 진입점이 표시된다」 → ②T-260804-090「상태 칸만 남는다」
  //   → ③T-260805-076「칸 자체가 없다」. 매번 지우는 대신 사실을 갱신해 회귀축을 유지한다.
  //
  //   ★이 본이 실제로 지키는 것은 오표시 방지다. entitlement.active 는 구독뿐 아니라
  //   ★광고제거(remove_ads) 쿠폰으로도 켜진다(PremiumEntitlementSource.removeAdsCoupon).
  //   그래서 「active 면 프리미엄 칸을 그린다」를 남겨 두면, ₩3,300 광고제거를 산 사람이
  //   자기가 사지도 않은 「메모요 프리미엄」 구독자로 표시된다. 아래 단언이 그 길을 막는다.
  testWidgets('엔티틀먼트가 살아 있어도 프리미엄 칸·가격이 뜨지 않는다', (tester) async {
    PremiumService.instance.entitlement.value = PremiumEntitlement(
      premium: true,
      productId: PremiumEntitlement.premiumProductId,
      expiresAt: DateTime(2999),
      source: PremiumEntitlementSource.subscription,
    );
    addTearDown(() {
      PremiumService.instance.entitlement.value =
          const PremiumEntitlement.inactive();
    });

    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    await tester.pumpAndSettle();
    // 칸이 없다는 단언이므로 스크롤로 화면 전체를 훑은 뒤 판정한다 —
    // ★안 훑고 findsNothing 을 부르면 "아직 안 보이는 것"을 "없는 것"으로 오판한다.
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -2000));
    await tester.pumpAndSettle();

    // ★양성 대조군 — 리스트 맨 아래(VersionFooter)가 잡히는지 먼저 본다. 이게 안 잡히면
    //   아래 findsNothing 두 줄은 「없다」가 아니라 「아직 안 그렸다」를 재고 있는 것이고,
    //   그때 이 테스트는 초록인 채로 아무것도 안 지킨다.
    expect(
      find.textContaining('마이너스베타스튜디오'),
      findsWidgets,
      reason: '스크롤이 리스트 끝에 도달하지 못했다 — 아래 부재 단언을 믿을 수 없다',
    );

    expect(
      find.text('메모요 프리미엄'),
      findsNothing,
      reason:
          '구독 폐지(T-260805-076) 후에도 프리미엄 칸이 남아 있다 — '
          '광고제거 구매자가 구독자로 오표시된다',
    );
    expect(
      find.textContaining('월 ₩1,900'),
      findsNothing,
      reason: '구독 판매 가격이 되살아났다 (T-260805-076 으로 상품 폐지)',
    );
  });

  // T-261206-017: 광고 제거 구매·복원 결과를 스낵바 한 줄로 알린다.
  //   종전에는 결제가 실패·취소·대기돼도 아무 말이 없었고, 복원은 결과와 상관없이
  //   「구매 내역을 복원하고 있어요.」만 떴다.
  group('광고 제거 구매·복원 결과 스낵바', () {
    late _FakeIapStore store;
    late RemoveAdsPurchase purchase;

    setUp(() {
      AdsService.instance.removeAds.value = false;
      store = _FakeIapStore();
      purchase = RemoveAdsPurchase.withStore(
        store,
        restoreTimeout: const Duration(seconds: 2),
      );
    });

    tearDown(() async {
      purchase.dispose();
      await store.updates.close();
      AdsService.instance.removeAds.value = false;
    });

    Future<void> pumpSettings(WidgetTester tester) async {
      tester.view.physicalSize = const Size(420, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await purchase.init();
      await tester.pumpWidget(
        MaterialApp(home: SettingsScreen(removeAdsPurchase: purchase)),
      );
      await tester.pumpAndSettle();
    }

    for (final (status, message) in const [
      (PurchaseStatus.canceled, '구매를 취소했어요'),
      (PurchaseStatus.error, '구매하지 못했어요. 잠시 뒤 다시 해 주세요'),
      (PurchaseStatus.pending, '결제 승인을 기다리고 있어요. 승인되면 광고가 사라져요'),
    ]) {
      testWidgets('구매가 ${status.name} 이면 「$message」 스낵바가 뜬다', (tester) async {
        store.buyResult = status;
        await pumpSettings(tester);

        await tester.tap(find.text('광고 제거'));
        await tester.pump();
        await tester.pump();

        expect(find.text(message), findsOneWidget);
        expect(
          find.text('지금은 상품을 준비 중이에요. 잠시 후 다시 시도해주세요.'),
          findsNothing,
          reason: '요청은 갔는데 「상품 준비 중」을 띄웠다',
        );
        expect(AdsService.instance.removeAds.value, isFalse);
      });
    }

    testWidgets('구매가 끝나면 「광고를 제거했어요」 스낵바와 광고 제거됨 칸이 뜬다', (tester) async {
      store.buyResult = PurchaseStatus.purchased;
      await pumpSettings(tester);

      await tester.tap(find.text('광고 제거'));
      await tester.pumpAndSettle();

      expect(find.text('광고를 제거했어요. 고마워요'), findsOneWidget);
      expect(find.text('광고 제거됨'), findsOneWidget);
      expect(AdsService.instance.removeAds.value, isTrue);
    });

    testWidgets('복원할 구매가 없으면 시간 상한 뒤 「복원할 구매가 없어요」가 뜬다', (tester) async {
      await pumpSettings(tester);

      await tester.tap(find.text('구매 복원'));
      await tester.pump();
      expect(find.text('구매 내역을 복원하고 있어요.'), findsNothing);
      expect(find.text('복원할 구매가 없어요'), findsNothing);

      await tester.pump(const Duration(seconds: 3));
      await tester.pump();

      expect(find.text('복원할 구매가 없어요'), findsOneWidget);
      expect(find.text('광고 제거를 복원했어요'), findsNothing);
      expect(AdsService.instance.removeAds.value, isFalse);
    });

    testWidgets('복원되면 「광고 제거를 복원했어요」가 뜨고 「없음」은 안 뜬다', (tester) async {
      store.restoreResult = PurchaseStatus.restored;
      await pumpSettings(tester);

      await tester.tap(find.text('구매 복원'));
      await tester.pump();
      await tester.pump();

      expect(find.text('광고 제거를 복원했어요'), findsOneWidget);
      expect(AdsService.instance.removeAds.value, isTrue);

      // 시간 상한(2초)을 넘기고, 첫 스낵바(4초)가 사라진 뒤 줄 서 있던 스낵바까지 다 띄운다.
      // ★첫 스낵바가 떠 있을 때만 보면 뒤에 줄 선 거짓 「없음」을 놓친다.
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('광고 제거를 복원했어요'), findsNothing, reason: '첫 스낵바가 아직 떠 있다');
      expect(find.text('복원할 구매가 없어요'), findsNothing);
    });

    testWidgets('영어 설정이면 결과 스낵바도 영어다', (tester) async {
      SettingsService.instance.languageCode.value = 'en';
      store.buyResult = PurchaseStatus.pending;
      await pumpSettings(tester);

      await tester.tap(find.text('Remove ads'));
      await tester.pump();
      await tester.pump();

      expect(
        find.text(
          'Waiting for payment approval. Ads will disappear once approved.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('설정 화면을 닫은 뒤 온 결과는 스낵바를 띄우지 않는다', (tester) async {
      await pumpSettings(tester);
      await tester.pumpWidget(const MaterialApp(home: Scaffold()));

      store.updates.add([store._details(PurchaseStatus.canceled)]);
      await tester.pump();
      await tester.pump();

      expect(find.text('구매를 취소했어요'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    // T-261206-027: 안드로이드는 결제 취소 때 상품 id 가 빈 갱신을 흘린다
    //   (in_app_purchase_android 0.5.0 in_app_purchase_android_platform.dart 331-352).
    testWidgets('안드로이드 꼴 빈 상품 id 취소가 오면 「구매를 취소했어요」 스낵바가 뜬다', (tester) async {
      await pumpSettings(tester);

      await tester.tap(find.text('광고 제거'));
      await tester.pump();
      store.updates.add([
        PurchaseDetails(
          purchaseID: '',
          productID: '',
          verificationData: PurchaseVerificationData(
            localVerificationData: '',
            serverVerificationData: '',
            source: 'google_play',
          ),
          transactionDate: null,
          status: PurchaseStatus.canceled,
        ),
      ]);
      await tester.pump();
      await tester.pump();

      expect(find.text('구매를 취소했어요'), findsOneWidget);
      expect(find.text('지금은 상품을 준비 중이에요. 잠시 후 다시 시도해주세요.'), findsNothing);
      expect(AdsService.instance.removeAds.value, isFalse);
    });
  });

  // T-261206-035: 켤 때 스토어 연결이 한 번 안 되면 그 실행 내내 「상품 준비중」으로 남았다.
  //   설정을 열면 상품 준비를 다시 하고, 받으면 가격을 보인다.
  testWidgets('켤 때 상품을 못 받았어도 설정을 열면 다시 준비해 가격을 보인다', (tester) async {
    tester.view.physicalSize = const Size(420, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    AdsService.instance.removeAds.value = false;
    final store = _LateIapStore();
    final purchase = RemoveAdsPurchase.withStore(store);
    addTearDown(() async {
      purchase.dispose();
      await store.updates.close();
    });

    // 앱을 켤 때 — 스토어 연결이 안 된다.
    await purchase.init();
    expect(purchase.available, isFalse);

    // 그 뒤 연결이 돌아온 상태에서 설정을 연다.
    store.storeAvailable = true;
    await tester.pumpWidget(
      MaterialApp(home: SettingsScreen(removeAdsPurchase: purchase)),
    );
    await tester.pumpAndSettle();

    expect(store.isAvailableCalls, 2, reason: '설정을 열 때 상품 준비를 다시 하지 않았다');
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, '광고 제거'),
        matching: find.text('₩3,300'),
      ),
      findsOneWidget,
    );
    expect(find.text('상품 준비중'), findsNothing);
  });
}
