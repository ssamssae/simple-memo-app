import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import 'ads_service.dart';

/// 광고 제거 구매·복원 결과 — 설정 화면이 손님에게 스낵바 한 줄로 알린다 (T-261206-017).
enum RemoveAdsResult {
  /// 구매가 끝나 광고를 껐다.
  purchased,

  /// 이전 구매를 복원해 광고를 껐다.
  restored,

  /// 손님이 결제를 취소했다.
  canceled,

  /// 결제가 실패했다 (스토어 오류 status 또는 구매 요청이 던진 예외).
  failed,

  /// 결제 승인을 기다린다 (보호자 승인·현금 결제 등). 승인되면 purchased 가 온다.
  pending,

  /// 복원을 불렀는데 [RemoveAdsPurchase.restoreTimeout] 안에 restored 가 오지 않았다.
  nothingToRestore,
}

/// '광고 제거' 비소모성 인앱결제 래퍼.
///
/// ⚠️ 출시 전 스토어 등록 필요 (아니키):
///  App Store Connect / Play Console 에 비소모성 상품 ID `remove_ads` 등록.
///  등록 전에는 queryProductDetails 가 빈 결과라 [available] 이 false 라서
///  설정의 구매 버튼이 "상품 준비중" 으로 비활성화된다.
class RemoveAdsPurchase {
  RemoveAdsPurchase._({
    InAppPurchase? store,
    this.restoreTimeout = defaultRestoreTimeout,
  }) : _store = store;
  static final RemoveAdsPurchase instance = RemoveAdsPurchase._();

  /// 시험용 — 가짜 스토어와 짧은 복원 시간 상한을 넣는다. 앱은 [instance] 를 쓴다.
  @visibleForTesting
  factory RemoveAdsPurchase.withStore(
    InAppPurchase store, {
    Duration restoreTimeout = defaultRestoreTimeout,
  }) => RemoveAdsPurchase._(store: store, restoreTimeout: restoreTimeout);

  static const String productId = 'remove_ads';

  /// 복원 요청이 끝난 뒤 restored 를 기다리는 시간.
  ///
  /// 안드로이드는 지난 구매를 조회해 흘린 뒤 요청이 끝나고, iOS 는 복원이 끝나야 요청이
  /// 끝난다. 그래서 restored 는 보통 요청이 끝나기 전에 이미 와 있다. 이 시간은 스트림
  /// 전달이 늦는 경우를 위한 여유다.
  static const Duration defaultRestoreTimeout = Duration(seconds: 5);

  final Duration restoreTimeout;

  final InAppPurchase? _store;
  InAppPurchase get _iap => _store ?? InAppPurchase.instance;

  StreamSubscription<List<PurchaseDetails>>? _sub;
  ProductDetails? _product;

  final StreamController<RemoveAdsResult> _results =
      StreamController<RemoveAdsResult>.broadcast();

  /// 복원 요청 뒤 restored 를 기다리는 중이면 true.
  bool _awaitingRestore = false;
  Timer? _restoreTimer;

  /// 구매·복원 결과. 듣는 쪽이 없을 때 온 결과는 버려진다(설정 화면이 떠 있을 때만 알린다).
  Stream<RemoveAdsResult> get results => _results.stream;

  /// 스토어에서 받은 정가 (미등록·미가용이면 null).
  String? get price => _product?.price;

  /// 구매 가능 여부 — 스토어에 상품이 등록돼 조회됐을 때만 true.
  bool get available => _product != null;

  /// 진행 중인 상품 준비. 동시에 불린 [init] 은 이 준비를 같이 기다린다.
  Future<void>? _preparing;

  /// 스토어 연결·결과 구독·상품 조회. 여러 번 불러도 안전하다 (T-261206-035).
  ///
  /// 앱을 켤 때 한 번 부르고, 설정 화면을 열 때와 [buy] 가 상품이 없을 때 다시 부른다.
  /// 켤 때 스토어 연결이 안 되면(비행기 모드·스토어 늦게 뜸) 종전에는 그 실행 내내
  /// 「상품 준비중」으로 남았다.
  ///  - 상품을 이미 받았으면 아무것도 하지 않는다.
  ///  - purchaseStream 구독은 처음 한 번만 — 두 번 들으면 구매 결과가 두 번 처리된다.
  ///  - 스토어를 못 쓰거나 조회가 비거나 예외가 나면 조용히 끝나고 다음 호출에서 다시 한다.
  Future<void> init() {
    if (_product != null) return Future<void>.value();
    return _preparing ??= _prepare().whenComplete(() => _preparing = null);
  }

  Future<void> _prepare() async {
    try {
      final isAvailable = await _iap.isAvailable();
      if (!isAvailable) return;
      _sub ??= _iap.purchaseStream.listen(
        _onPurchaseUpdates,
        onDone: () => _sub?.cancel(),
        onError: (Object _) {},
      );
      final resp = await _iap.queryProductDetails({productId});
      if (resp.productDetails.isNotEmpty) {
        _product = resp.productDetails.first;
      }
    } catch (_) {
      // 조용히 끝낸다 — 다음 init 에서 다시 준비한다.
    }
  }

  Future<void> _onPurchaseUpdates(List<PurchaseDetails> purchases) async {
    for (final p in purchases) {
      if (p.productID.isEmpty) {
        _onUnnamedUpdate(p);
        continue;
      }
      if (p.productID != productId) continue;
      final result = switch (p.status) {
        PurchaseStatus.purchased => RemoveAdsResult.purchased,
        PurchaseStatus.restored => RemoveAdsResult.restored,
        PurchaseStatus.canceled => RemoveAdsResult.canceled,
        PurchaseStatus.error => RemoveAdsResult.failed,
        PurchaseStatus.pending => RemoveAdsResult.pending,
      };
      if (p.status == PurchaseStatus.purchased ||
          p.status == PurchaseStatus.restored) {
        // 광고가 꺼졌으니 「복원할 구매 없음」 판정을 거둔다. 저장 await 전에 거둬야
        // 그 사이에 시간 상한이 지나도 거짓 「없음」이 나가지 않는다.
        _stopAwaitingRestore();
        // ★광고를 끄는 축은 이 한 줄이다 — 로컬 저장이라 서버가 없어도 완결된다.
        //
        //   종전에는 바로 뒤에 `PremiumService.claimRemoveAdsCoupon(p)` 서버 왕복이
        //   붙어 있었고 try/catch 로 감싸여 있었다. 그 엔드포인트
        //   (`/api/memoyo/entitlement/remove-ads-coupon`)의 백엔드는 만들어진 적이
        //   없어 항상 실패했고, 실패가 삼켜졌으므로 ★관측 가능한 동작은 이 줄 하나가
        //   전부였다. T-260830-013 에서 그 죽은 왕복을 걷었다 — 구매 결과는 이전과
        //   동일하다(광고 즉시 꺼짐). 회귀축 = test/services/remove_ads_purchase_test.dart.
        await AdsService.instance.setRemoveAds(true);
      }
      _emit(result);
      if (p.pendingCompletePurchase) {
        await _iap.completePurchase(p);
      }
    }
  }

  /// 상품 id 가 빈 갱신 — 안드로이드 Play 결제가 끝났는데 구매 목록이 비었을 때 온다 (T-261206-027).
  ///
  /// in_app_purchase_android 0.5.0 (`in_app_purchase_android_platform.dart` 331-352) 은 이때
  /// productID `''` 인 PurchaseDetails 하나를 흘린다: 손님 취소면 canceled, 응답 ok 면
  /// purchased, 그 밖은 error. 취소·실패는 손님에게 알린다.
  ///
  /// 광고는 끄지 않는다 — 무엇을 샀는지 알 수 없다. 빈 id 의 purchased·restored·pending 은
  /// 무시한다. completePurchase 도 부르지 않는다 — 이 갱신은 GooglePlayPurchaseDetails 가
  /// 아니라서 안드로이드 completePurchase 가 형 변환에서 던진다(마칠 거래도 없다).
  void _onUnnamedUpdate(PurchaseDetails p) {
    switch (p.status) {
      case PurchaseStatus.canceled:
        _emit(RemoveAdsResult.canceled);
      case PurchaseStatus.error:
        _emit(RemoveAdsResult.failed);
      case PurchaseStatus.purchased:
      case PurchaseStatus.restored:
      case PurchaseStatus.pending:
        break;
    }
  }

  /// 구매 시도. 상품 미등록(미가용)이거나 스토어가 요청을 받지 않으면 false 를 반환.
  ///
  /// 상품을 아직 못 받았으면 [init] 으로 한 번 더 준비한 뒤 판단한다 (T-261206-035).
  ///
  /// 구매 요청이 예외를 던지면 [RemoveAdsResult.failed] 를 알리고 true 를 돌려준다 —
  /// 결과는 이미 알렸으니 부르는 쪽이 「상품 준비 중」을 덧붙이지 않게 한다.
  Future<bool> buy() async {
    if (_product == null) await init();
    final product = _product;
    if (product == null) return false;
    try {
      return await _iap.buyNonConsumable(
        purchaseParam: PurchaseParam(productDetails: product),
      );
    } catch (_) {
      _emit(RemoveAdsResult.failed);
      return true;
    }
  }

  /// 이전 구매 복원 (기기 변경·재설치 시).
  ///
  /// 복원 요청이 끝난 뒤 [restoreTimeout] 안에 restored 가 오지 않으면
  /// [RemoveAdsResult.nothingToRestore] 를 알린다. 요청이 예외를 던지면 그대로 던지고
  /// 「없음」은 알리지 않는다.
  Future<void> restore() async {
    _stopAwaitingRestore();
    // 스토어는 요청이 끝나기 전에 restored 를 흘릴 수 있어서 요청 전에 기다림을 켠다.
    _awaitingRestore = true;
    try {
      await _iap.restorePurchases();
    } catch (_) {
      _stopAwaitingRestore();
      rethrow;
    }
    if (!_awaitingRestore) return; // 요청 중에 이미 복원됐다.
    _restoreTimer = Timer(restoreTimeout, () {
      if (!_awaitingRestore) return;
      _stopAwaitingRestore();
      _emit(RemoveAdsResult.nothingToRestore);
    });
  }

  void _stopAwaitingRestore() {
    _awaitingRestore = false;
    _restoreTimer?.cancel();
    _restoreTimer = null;
  }

  void _emit(RemoveAdsResult result) {
    if (!_results.isClosed) _results.add(result);
  }

  void dispose() {
    _sub?.cancel();
    _stopAwaitingRestore();
    _results.close();
  }
}
