// T-261206-017: 광고 제거 구매·복원 결과를 손님에게 알린다.
//
// 지키는 것:
//  - 기존 동작 그대로: purchased·restored 면 광고를 끄고, pendingCompletePurchase 면 completePurchase.
//  - 결과 알림: purchased · restored · canceled · failed(error) · pending 이 [RemoveAdsPurchase.results] 로 나간다.
//  - 다른 상품 id 는 무시한다.
//  - (T-261206-027) 안드로이드 꼴 빈 상품 id 의 canceled·error 는 결과로 알리고, 빈 id 의 나머지는 무시한다.
//  - 복원 뒤 정해 둔 시간 안에 restored 가 안 오면 「복원할 구매 없음」 결과가 나간다.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simple_memo_app/services/ads_service.dart';
import 'package:simple_memo_app/services/remove_ads_purchase.dart';

PurchaseDetails _purchase(
  PurchaseStatus status, {
  String productId = RemoveAdsPurchase.productId,
  bool pendingComplete = false,
}) {
  return PurchaseDetails(
    productID: productId,
    verificationData: PurchaseVerificationData(
      localVerificationData: '',
      serverVerificationData: '',
      source: 'test',
    ),
    transactionDate: null,
    status: status,
  )..pendingCompletePurchase = pendingComplete;
}

/// 스토어 가짜. 결제 결과는 [updates] 로 흘린다.
class _FakeStore implements InAppPurchase {
  final updates = StreamController<List<PurchaseDetails>>.broadcast();
  final completed = <PurchaseDetails>[];
  int buyCalls = 0;
  Object? buyError;
  Object? restoreError;

  /// restorePurchases 가 끝나기 전에 스토어가 흘리는 결과 (안드로이드·iOS 모두 이 순서가 있다).
  List<PurchaseDetails>? restoreEmits;

  @override
  Stream<List<PurchaseDetails>> get purchaseStream => updates.stream;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<ProductDetailsResponse> queryProductDetails(
    Set<String> identifiers,
  ) async {
    return ProductDetailsResponse(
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
  }

  @override
  Future<bool> buyNonConsumable({required PurchaseParam purchaseParam}) async {
    buyCalls++;
    final error = buyError;
    if (error != null) throw error;
    return true;
  }

  @override
  Future<void> completePurchase(PurchaseDetails purchase) async {
    completed.add(purchase);
  }

  @override
  Future<void> restorePurchases({String? applicationUserName}) async {
    final error = restoreError;
    if (error != null) throw error;
    final emits = restoreEmits;
    if (emits != null) updates.add(emits);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// 스트림 전달과 그 뒤의 await(광고 끄기 저장) 를 다 흘려보낸다.
Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 5));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeStore store;
  late RemoveAdsPurchase purchase;
  late List<RemoveAdsResult> results;
  late StreamSubscription<RemoveAdsResult> sub;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    AdsService.instance.removeAds.value = false;
    store = _FakeStore();
    purchase = RemoveAdsPurchase.withStore(
      store,
      restoreTimeout: const Duration(milliseconds: 40),
    );
    results = [];
    sub = purchase.results.listen(results.add);
    await purchase.init();
  });

  tearDown(() async {
    await sub.cancel();
    purchase.dispose();
    await store.updates.close();
    AdsService.instance.removeAds.value = false;
  });

  test('스토어 상품이 조회되면 구매 가능하고 가격을 보인다', () {
    expect(purchase.available, isTrue);
    expect(purchase.price, '₩3,300');
  });

  test('purchased → 광고가 꺼지고 completePurchase 를 부르고 결과 purchased', () async {
    final p = _purchase(PurchaseStatus.purchased, pendingComplete: true);
    store.updates.add([p]);
    await _settle();

    expect(AdsService.instance.removeAds.value, isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('remove_ads_purchased'), isTrue);
    expect(store.completed, [same(p)]);
    expect(results, [RemoveAdsResult.purchased]);
  });

  test('restored → 광고가 꺼지고 결과 restored', () async {
    store.updates.add([
      _purchase(PurchaseStatus.restored, pendingComplete: true),
    ]);
    await _settle();

    expect(AdsService.instance.removeAds.value, isTrue);
    expect(store.completed, hasLength(1));
    expect(results, [RemoveAdsResult.restored]);
  });

  test('canceled → 광고는 그대로이고 결과 canceled', () async {
    store.updates.add([_purchase(PurchaseStatus.canceled)]);
    await _settle();

    expect(AdsService.instance.removeAds.value, isFalse);
    expect(results, [RemoveAdsResult.canceled]);
  });

  test('error → 광고는 그대로이고 결과 failed, 남은 거래는 completePurchase', () async {
    final p = _purchase(PurchaseStatus.error, pendingComplete: true)
      ..error = IAPError(source: 'test', code: 'x', message: 'boom');
    store.updates.add([p]);
    await _settle();

    expect(AdsService.instance.removeAds.value, isFalse);
    expect(store.completed, [same(p)]);
    expect(results, [RemoveAdsResult.failed]);
  });

  test('pending → 광고는 그대로이고 결과 pending', () async {
    store.updates.add([_purchase(PurchaseStatus.pending)]);
    await _settle();

    expect(AdsService.instance.removeAds.value, isFalse);
    expect(store.completed, isEmpty);
    expect(results, [RemoveAdsResult.pending]);
  });

  test('다른 상품 id 는 무시한다 — 광고도 결과도 completePurchase 도 없다', () async {
    store.updates.add([
      _purchase(
        PurchaseStatus.purchased,
        productId: 'premium_monthly',
        pendingComplete: true,
      ),
    ]);
    await _settle();

    expect(AdsService.instance.removeAds.value, isFalse);
    expect(store.completed, isEmpty);
    expect(results, isEmpty);
  });

  // T-261206-027: 안드로이드 Play 결제가 취소·오류로 끝나 구매 목록이 비면
  //   in_app_purchase_android 0.5.0 (lib/src/in_app_purchase_android_platform.dart 331-352) 은
  //   productID 가 '' 인 갱신 하나를 흘린다. 이것도 이 래퍼의 결과로 받아야 손님이 결과를 본다.
  test(
    '안드로이드 빈 상품 id + canceled → 결과 canceled, 광고 그대로, completePurchase 없음',
    () async {
      store.updates.add([_purchase(PurchaseStatus.canceled, productId: '')]);
      await _settle();

      expect(results, [RemoveAdsResult.canceled]);
      expect(AdsService.instance.removeAds.value, isFalse);
      expect(store.completed, isEmpty);
    },
  );

  test(
    '안드로이드 빈 상품 id + error → 결과 failed, 광고 그대로, completePurchase 없음',
    () async {
      store.updates.add([
        _purchase(PurchaseStatus.error, productId: '')
          ..error = IAPError(source: 'test', code: 'x', message: 'boom'),
      ]);
      await _settle();

      expect(results, [RemoveAdsResult.failed]);
      expect(AdsService.instance.removeAds.value, isFalse);
      expect(store.completed, isEmpty);
    },
  );

  test('안드로이드 빈 상품 id + purchased·restored·pending → 광고 그대로, 결과 없음', () async {
    // 응답이 ok 인데 구매 목록이 비면 플러그인은 빈 id 의 purchased 를 흘린다 — 무엇을 샀는지 모르니 광고를 끄지 않는다.
    store.updates.add([
      _purchase(PurchaseStatus.purchased, productId: '', pendingComplete: true),
      _purchase(PurchaseStatus.restored, productId: ''),
      _purchase(PurchaseStatus.pending, productId: ''),
    ]);
    await _settle();

    expect(AdsService.instance.removeAds.value, isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('remove_ads_purchased'), isNot(isTrue));
    expect(results, isEmpty);
    expect(store.completed, isEmpty);
  });

  test('buyNonConsumable 이 던지면 결과 failed 를 알리고 요청은 처리됨(true)', () async {
    store.buyError = StateError('store down');

    final ok = await purchase.buy();
    await _settle();

    expect(store.buyCalls, 1);
    expect(ok, isTrue, reason: 'false 면 설정 화면이 「상품 준비 중」을 잘못 띄운다');
    expect(results, [RemoveAdsResult.failed]);
  });

  test('복원 뒤 시간 안에 restored 가 없으면 결과 nothingToRestore', () async {
    await purchase.restore();
    await _settle();
    expect(results, isEmpty, reason: '시간 상한 전에는 아직 판정하지 않는다');

    await Future<void>.delayed(const Duration(milliseconds: 80));

    expect(results, [RemoveAdsResult.nothingToRestore]);
    expect(AdsService.instance.removeAds.value, isFalse);
  });

  test('복원 중에 restored 가 오면 restored 만 알리고 「없음」은 알리지 않는다', () async {
    store.restoreEmits = [
      _purchase(PurchaseStatus.restored, pendingComplete: true),
    ];

    await purchase.restore();
    await Future<void>.delayed(const Duration(milliseconds: 80));

    expect(results, [RemoveAdsResult.restored]);
    expect(AdsService.instance.removeAds.value, isTrue);
  });

  test('복원 뒤 시간 안에 늦게 restored 가 와도 restored 만 알린다', () async {
    await purchase.restore();
    store.updates.add([_purchase(PurchaseStatus.restored)]);
    await Future<void>.delayed(const Duration(milliseconds: 80));

    expect(results, [RemoveAdsResult.restored]);
  });

  test('restorePurchases 가 던지면 그대로 던지고 「없음」은 알리지 않는다', () async {
    store.restoreError = StateError('billing unavailable');

    await expectLater(purchase.restore(), throwsStateError);
    await Future<void>.delayed(const Duration(milliseconds: 80));

    expect(results, isEmpty);
  });
}
