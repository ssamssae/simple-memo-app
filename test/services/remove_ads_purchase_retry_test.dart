// T-261206-035: 켤 때 스토어 연결이 한 번 안 돼도 광고 제거 상품 준비를 다시 시도한다.
//
// 지키는 것:
//  - init 을 다시 부르면 다시 준비한다 (스토어를 못 썼거나 상품 조회가 비었거나 예외가 났을 때).
//  - purchaseStream 구독은 몇 번을 불러도 1번 — 구매 결과가 두 번 처리되지 않는다.
//  - 상품을 이미 받았으면 다시 조회하지 않고, 동시에 불리면 진행 중인 같은 준비를 기다린다.
//  - buy() 는 상품이 없으면 한 번 더 준비한 뒤 구매를 요청하고, 그래도 없으면 false.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simple_memo_app/services/ads_service.dart';
import 'package:simple_memo_app/services/remove_ads_purchase.dart';

/// 스토어 가짜. 스토어 가용·상품 등록을 시험 도중에 바꿀 수 있고, 부른 수를 센다.
class _FakeStore implements InAppPurchase {
  final updates = StreamController<List<PurchaseDetails>>.broadcast();

  /// isAvailable 이 돌려줄 값.
  bool storeAvailable = true;

  /// queryProductDetails 가 상품을 돌려줄지.
  bool hasProduct = true;

  /// 다음 isAvailable 호출이 던질 예외 (한 번 던지고 지운다).
  Object? availableError;

  int isAvailableCalls = 0;
  int queryCalls = 0;
  int buyCalls = 0;

  /// purchaseStream 을 실제로 들은 수.
  int listens = 0;

  @override
  Stream<List<PurchaseDetails>> get purchaseStream =>
      Stream<List<PurchaseDetails>>.multi((controller) {
        listens++;
        final sub = updates.stream.listen(
          controller.add,
          onError: controller.addError,
          onDone: controller.close,
        );
        controller.onCancel = sub.cancel;
      });

  @override
  Future<bool> isAvailable() async {
    isAvailableCalls++;
    final error = availableError;
    if (error != null) {
      availableError = null;
      throw error;
    }
    return storeAvailable;
  }

  @override
  Future<ProductDetailsResponse> queryProductDetails(
    Set<String> identifiers,
  ) async {
    queryCalls++;
    return ProductDetailsResponse(
      productDetails: [
        if (hasProduct)
          ProductDetails(
            id: RemoveAdsPurchase.productId,
            title: '광고 제거',
            description: '광고 제거',
            price: '₩3,300',
            rawPrice: 3300,
            currencyCode: 'KRW',
          ),
      ],
      notFoundIDs: hasProduct ? const [] : const [RemoveAdsPurchase.productId],
    );
  }

  @override
  Future<bool> buyNonConsumable({required PurchaseParam purchaseParam}) async {
    buyCalls++;
    return true;
  }

  @override
  Future<void> completePurchase(PurchaseDetails purchase) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

PurchaseDetails _purchased() => PurchaseDetails(
  productID: RemoveAdsPurchase.productId,
  verificationData: PurchaseVerificationData(
    localVerificationData: '',
    serverVerificationData: '',
    source: 'test',
  ),
  transactionDate: null,
  status: PurchaseStatus.purchased,
);

/// 스트림 전달과 그 뒤의 await(광고 끄기 저장) 를 다 흘려보낸다.
Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 5));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeStore store;
  late RemoveAdsPurchase purchase;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AdsService.instance.removeAds.value = false;
    store = _FakeStore();
    purchase = RemoveAdsPurchase.withStore(store);
  });

  tearDown(() async {
    purchase.dispose();
    await store.updates.close();
    AdsService.instance.removeAds.value = false;
  });

  test('처음 init 때 스토어를 못 쓰면 상품이 없고, 다시 init 하면 상품이 생긴다', () async {
    store.storeAvailable = false;
    await purchase.init();
    expect(purchase.available, isFalse);

    store.storeAvailable = true;
    await purchase.init();
    expect(purchase.available, isTrue);
    expect(purchase.price, '₩3,300');
  });

  test('처음 init 때 상품 조회가 비면, 다시 init 하면 상품이 생긴다', () async {
    store.hasProduct = false;
    await purchase.init();
    expect(purchase.available, isFalse);

    store.hasProduct = true;
    await purchase.init();
    expect(purchase.available, isTrue);
  });

  test('처음 init 때 스토어가 던져도 조용히 끝나고, 다시 init 하면 상품이 생긴다', () async {
    store.availableError = StateError('billing service disconnected');
    await expectLater(purchase.init(), completes);
    expect(purchase.available, isFalse);

    await purchase.init();
    expect(purchase.available, isTrue);
  });

  test('init 을 세 번 불러도 purchaseStream 구독은 1번이고 구매 결과도 1번만 처리한다', () async {
    store.hasProduct = false;
    await purchase.init();
    await purchase.init();
    store.hasProduct = true;
    await purchase.init();
    expect(store.listens, 1);

    final results = <RemoveAdsResult>[];
    final sub = purchase.results.listen(results.add);
    addTearDown(sub.cancel);
    store.updates.add([_purchased()]);
    await _settle();

    expect(results, [RemoveAdsResult.purchased]);
  });

  test('상품을 이미 받았으면 init 을 다시 불러도 스토어에 다시 묻지 않는다', () async {
    await purchase.init();
    await purchase.init();

    expect(store.isAvailableCalls, 1);
    expect(store.queryCalls, 1);
  });

  test('init 이 동시에 두 번 불리면 진행 중인 같은 준비를 기다린다', () async {
    await Future.wait([purchase.init(), purchase.init()]);

    expect(store.isAvailableCalls, 1);
    expect(store.queryCalls, 1);
    expect(purchase.available, isTrue);
  });

  test('상품이 없을 때 buy() 는 다시 준비해서 상품이 생기면 구매를 요청한다', () async {
    store.storeAvailable = false;
    await purchase.init();
    expect(purchase.available, isFalse);

    store.storeAvailable = true;
    final ok = await purchase.buy();

    expect(ok, isTrue);
    expect(store.buyCalls, 1);
  });

  test('다시 준비해도 상품이 없으면 buy() 는 false 이고 구매를 요청하지 않는다', () async {
    store.storeAvailable = false;
    await purchase.init();

    final ok = await purchase.buy();

    expect(ok, isFalse);
    expect(store.buyCalls, 0);
    expect(store.isAvailableCalls, 2, reason: 'buy() 가 준비를 다시 시도하지 않았다');
  });
}
