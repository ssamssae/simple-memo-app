import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// T-261204-064: 이용약관이 판매 종료된 상품·없어진 기능을 적고 있으면 안 된다.
// 구독(premium_monthly)은 T-260805-076 으로 코드까지 걷었고 지금 파는 것은 광고 제거
// 단품(remove_ads) 하나다. 그런데 앱 설정 「이용약관」(settings_screen.dart → 이 파일)은
// 7/16 판 그대로 월 자동 갱신 구독·30일 감사 쿠폰·AI 요약을 적고 있었다.
// 본보기 = test/legal/privacy_policy_no_removed_features_test.dart (T-261113-033).
void main() {
  final text = File('docs/legal/terms-of-service.md').readAsStringSync();

  test('없어진 판매·기능을 적지 않는다', () {
    for (final word in [
      'premium_monthly',
      '프리미엄',
      '구독',
      '자동 갱신',
      '쿠폰',
      'AI 요약',
      'AI 기능',
      '말로 검색',
      '말로 찾기',
      '뜻으로 찾기',
    ]) {
      expect(text.contains(word), isFalse, reason: '약관에 「$word」가 남아 있다');
    }
  });

  test('지금 파는 광고 제거 1회 구매·구매 복원·스토어 환불을 적는다', () {
    for (final word in [
      '광고 제거',
      '1회 구매',
      '구매 복원',
      'App Store',
      'Google Play',
    ]) {
      expect(text.contains(word), isTrue, reason: '약관에 「$word」가 없다');
    }
    expect(
      RegExp(r'환불[^\n]*(App Store|Google Play)[^\n]*정책').hasMatch(text),
      isTrue,
      reason: '환불이 스토어 정책을 따른다는 문장이 없다',
    );
  });

  test('약관의 상품 ID 가 앱이 파는 상품 ID 와 같다', () {
    final code = File(
      'lib/services/remove_ads_purchase.dart',
    ).readAsStringSync();
    final id = RegExp(
      r"static const String productId = '([^']+)';",
    ).firstMatch(code)?.group(1);
    expect(id, isNotNull, reason: 'remove_ads_purchase.dart 에서 productId 를 못 읽었다');
    expect(text.contains('`$id`'), isTrue, reason: '약관에 상품 ID `$id` 가 없다');
  });

  test('절 번호가 1부터 빠짐없이 이어진다', () {
    final numbers = RegExp(
      r'^## (\d+)\.',
      multiLine: true,
    ).allMatches(text).map((m) => int.parse(m.group(1)!)).toList();
    expect(numbers, isNotEmpty);
    expect(numbers, List.generate(numbers.length, (i) => i + 1));
  });
}
