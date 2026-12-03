import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// T-261203-143 — iOS 앱 기본 언어가 영어(en)라 시스템 편집 메뉴·권한 창이 영어로 뜰 수 있었다.
/// 앱 언어를 한국어로 선언한다.
void main() {
  test('Xcode 프로젝트 기본 언어는 ko 이고 knownRegions 에 ko 가 있다', () {
    final pbx = File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();

    expect(pbx, contains('developmentRegion = ko;'));
    expect(pbx, isNot(contains('developmentRegion = en;')));
    final regions = RegExp(r'knownRegions = \(([^)]*)\);').firstMatch(pbx);
    expect(regions, isNotNull);
    expect(
      regions!.group(1)!.split(',').map((e) => e.trim()),
      contains('ko'),
    );
  });

  test('Info.plist 는 CFBundleLocalizations 로 ko 를 선언한다', () {
    final plist = File('ios/Runner/Info.plist').readAsStringSync();

    expect(
      RegExp(
        r'<key>CFBundleLocalizations</key>\s*<array>\s*<string>ko</string>',
      ).hasMatch(plist),
      isTrue,
    );
  });

  // 앱은 설정에서 English 를 고를 수 있다(supportedLocales [ko, en]).
  // ko 만 선언하면 영어 기기에서도 iOS 시스템 창(권한·사진·카메라·공유·파일)이 한국어로 뜬다.
  test('CFBundleLocalizations 배열은 ko 와 en 을 모두 담고 ko 가 첫 항목이다', () {
    final plist = File('ios/Runner/Info.plist').readAsStringSync();

    final array = RegExp(
      r'<key>CFBundleLocalizations</key>\s*<array>(.*?)</array>',
      dotAll: true,
    ).firstMatch(plist);
    expect(array, isNotNull);
    final langs = RegExp(r'<string>([^<]*)</string>')
        .allMatches(array!.group(1)!)
        .map((m) => m.group(1)!.trim())
        .toList();

    expect(langs, containsAll(<String>['ko', 'en']));
    expect(langs.first, 'ko');
  });
}
