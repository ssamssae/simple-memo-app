import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// T-261113-033: 처리방침이 없어진 기능을 적고 있으면 안 된다.
// 대종님 2026-11-13 「말로요제미나이 없앴는데 왜있지」「ai기능도 없는데」 — AI 요약(T-260804-062)과
// 말로 검색(Gemini, T-261103-001 오프보딩)이 없어진 뒤에도 7/16 판 문구가 앱 안과 스토어 처리방침
// 주소(fastlane/metadata/privacy_url.txt → 이 파일)에 남아 있었다.
void main() {
  final text = File('docs/legal/privacy-policy.md').readAsStringSync();

  test('없어진 AI·서버 처리업체를 적지 않는다', () {
    for (final word in [
      'Anthropic',
      'Gemini',
      'Cloudflare',
      'Worker',
      'AI 요약',
      '말로 검색',
      '임베딩',
      '일별 AI 사용',
    ]) {
      expect(text.contains(word), isFalse, reason: '처리방침에 「$word」가 남아 있다');
    }
  });

  test('지금 쓰는 처리업체 3곳과 문의처는 적는다', () {
    for (final word in [
      'Google Drive',
      'Google Mobile Ads',
      'Apple App Store / Google Play',
      'minusbetastudio@gmail.com',
    ]) {
      expect(text.contains(word), isTrue, reason: '처리방침에 「$word」가 없다');
    }
  });

  test('스토어 처리방침 주소가 이 파일을 가리킨다', () {
    final url = File('fastlane/metadata/privacy_url.txt').readAsStringSync().trim();
    expect(url.endsWith('/docs/legal/privacy-policy.md'), isTrue, reason: url);
  });

  // T-261206-024: 휴지통은 자동으로 비우지 않는다 — 도움말 helpDeleteAnswer(lib/l10n/app_strings.dart)
  // 「자동으로 지워지지 않습니다」와 맞아야 한다. 기간으로 메모를 지우는 코드는 lib 에 없다.
  test('휴지통 메모를 기간 뒤 자동 삭제한다고 적지 않는다', () {
    expect(text.contains('최대 30일'), isFalse, reason: '처리방침에 「최대 30일」이 남아 있다');
    expect(text.contains('자동으로 지워지지 않'), isTrue,
        reason: '처리방침에 휴지통이 자동으로 지워지지 않는다는 문장이 없다');
  });

  // T-261206-024: Drive 백업은 올린 뒤 메모요 폴더의 백업을 최근 7개만 남긴다
  // (lib/services/drive_backup_service.dart uploadAndRotateForTest → rotateForTest keep: 7).
  // iCloud·파일 백업 줄의 「직접 삭제할 때까지 보관됩니다」는 그대로 맞으므로 Drive 줄만 본다.
  test('Drive 백업은 최근 7개만 남긴다고 적는다', () {
    final driveLines = text
        .split('\n')
        .where((line) => line.startsWith('- Drive 백업 파일은'))
        .toList();
    expect(driveLines, hasLength(1), reason: '「- Drive 백업 파일은」 줄이 하나가 아니다');
    final driveLine = driveLines.single;
    expect(driveLine.contains('최근 7개'), isTrue, reason: driveLine);
    expect(driveLine.contains('삭제할 때까지 보관됩니다'), isFalse, reason: driveLine);
  });
}
