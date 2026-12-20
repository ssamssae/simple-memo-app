import 'package:flutter_test/flutter_test.dart';
import 'package:simple_memo_app/l10n/app_strings.dart';

/// T-261220-121 웹판(memo.kangdaejong.com)은 메모를 서버(D1)에 저장한다.
/// 웹판 첫 안내·도움말이 「이 기기에 보관」이라고 말하지 않게 고정한다.
/// 앱(아이폰·안드로이드) 문구는 그대로 「이 기기」다.
void main() {
  const deviceKo = '이 기기에 보관';
  const deviceKoHelp = '기본적으로 이 기기에 저장';

  test('웹판 한국어 안내·도움말은 서버 저장을 말한다', () {
    final s = AppStrings.fromCode('ko', isWeb: true);
    expect(s.onboardingQuickBody, isNot(contains(deviceKo)));
    expect(s.onboardingQuickBody, contains('서버'));
    expect(s.helpStorageAnswer, isNot(contains(deviceKoHelp)));
    expect(s.helpStorageAnswer, contains('서버'));
  });

  test('웹판 영어 안내·도움말은 서버 저장을 말한다', () {
    final s = AppStrings.fromCode('en', isWeb: true);
    expect(s.onboardingQuickBody, isNot(contains('stay on this device')));
    expect(s.onboardingQuickBody, contains('server'));
    expect(s.helpStorageAnswer, isNot(contains('locally on your device')));
    expect(s.helpStorageAnswer, contains('server'));
  });

  test('앱(웹 아님) 문구는 그대로 이 기기 저장을 말한다', () {
    final ko = AppStrings.fromCode('ko', isWeb: false);
    expect(ko.onboardingQuickBody, contains(deviceKo));
    expect(ko.helpStorageAnswer, contains(deviceKoHelp));
    final en = AppStrings.fromCode('en', isWeb: false);
    expect(en.onboardingQuickBody, contains('stay on this device'));
    expect(en.helpStorageAnswer, contains('locally on your device'));
  });

  test('시험 환경 기본값은 앱 문구다(kIsWeb=false)', () {
    expect(AppStrings.fromCode('ko').onboardingQuickBody, contains(deviceKo));
  });
}
