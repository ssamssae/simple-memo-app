import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// T-261204-062: 앱 설정 「이용약관」이 여는 파일이 지금 판매물과 맞는지 본다.
// 판매 종료된 구독(premium_monthly)·AI 요약·말로 검색을 현재 상품처럼 적으면 안 된다.
// 판매 종료 사실을 말하는 한 줄은 허용한다. 광고 제거·메모 저장·Drive 백업·데이터 책임
// 문장과 시행일 2026-12-20 은 유지한다.
void main() {
  final text = File('docs/legal/terms-of-service.md').readAsStringSync();
  final lines = text.split('\n');

  const forbiddenAsCurrentProduct = [
    'premium_monthly',
    'AI 요약',
    '말로 검색',
    '자동으로 갱신',
  ];

  bool isDiscontinuedMention(String line) {
    return line.contains('판매 종료') || line.contains('더 이상 제공하지 않');
  }

  test('금지 문구가 현재 상품 문맥에 없다', () {
    final hits = <String>[];
    for (final line in lines) {
      if (isDiscontinuedMention(line)) continue;
      for (final word in forbiddenAsCurrentProduct) {
        if (line.contains(word)) {
          hits.add('$word :: $line');
        }
      }
    }
    expect(
      hits,
      isEmpty,
      reason: '약관이 판매 종료 상품·기능을 현재처럼 적는다:\n${hits.join('\n')}',
    );
  });

  test('광고 제거·메모 저장·Drive 백업·데이터 책임 문장을 유지한다', () {
    for (final word in [
      'remove_ads',
      '광고 제거',
      '1회 구매',
      '구매 복원',
      '메모는 기본적으로 이용자 기기에 저장됩니다',
      'Google Drive',
      '백업·복원 및 데이터 보존의 최종 책임은 이용자에게 있습니다',
    ]) {
      expect(text.contains(word), isTrue, reason: '약관에 「$word」가 없다');
    }
  });

  test('시행일 및 최종 개정일이 2026-12-20 이다', () {
    expect(
      text.contains('시행일 및 최종 개정일: 2026-12-20'),
      isTrue,
      reason: '약관 시행일이 2026-12-20 이 아니다',
    );
  });
}
