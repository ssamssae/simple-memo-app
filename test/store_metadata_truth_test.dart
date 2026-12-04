import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// T-261204-054: 스토어 소개 글이 앱과 다르면 거짓 신고다.
//
// 메모요는 Google Mobile Ads 배너를 띄우고 광고 제거(remove_ads) 단품 하나를 판다.
// 그런데 정본 docs/store-assets/metadata.md 의 Play 긴 설명은 판매가 끝난 월 구독
// (premium_monthly)·AI 요약·감사 쿠폰을 팔고 있었고, 5월 ASO 기록은 「광고 없는」
// 「광고 0, 인앱결제 0」이라 적고 있었다. 이 글대로 콘솔에 들어가면 Play 정책 위반
// (광고 포함 거짓 신고)이고 App Store 는 2.3 으로 반려한다.
//
// 이 시험은 코드 사실(pubspec 의존성·lib 판매 코드·말로 찾기 스위치)을 직접 읽고,
// 그 사실과 반대로 신고하는 문구가 지금 쓰는 소개 글에 다시 들어오면 실패한다.
//
// ■건너뛰는 것
//   - 첫 줄이 [oldRecordMarker] 로 시작하는 파일(날짜 붙은 옛 기록).
//   - 제목에 「폐지 기록」이 든 절(없어진 상품의 이력).

const oldRecordMarker = '> 옛 기록(광고·구매 붙기 전 문구)';
const canonicalPath = 'docs/store-assets/metadata.md';
const storeTextRoots = [
  'docs/store-assets',
  'docs/store/drafts',
  'fastlane/metadata',
];

// 광고가 없다고 신고하는 꼴.
// 「광고 제거를 사면 광고 없이 쓸 수 있어요」처럼 맞는 문장은 걸리지 않게 좁혔다.
final adFreeClaims = <RegExp>[
  RegExp(r'광고(\s*[·,/]\s*[가-힣]+)*\s*없음'), // 광고 없음 · 광고·계정 없음
  RegExp(r'광고\s*없는'),
  RegExp(r'광고\s*0(?![\d원])'),
  RegExp(r'광고\s*포함(\s*여부)?」?\s*[:：]\s*(아니오|아니요|없음)'),
  RegExp(r'\bad[-\s]?free\b', caseSensitive: false),
  RegExp(r'\bno ads\b', caseSensitive: false),
  RegExp(r'\bcontains ads\s*[:：]\s*no\b', caseSensitive: false),
  RegExp(r'広告なし|広告ゼロ'),
];

// 인앱결제가 없다고 신고하는 꼴.
final noPurchaseClaims = <RegExp>[
  RegExp(
    r'\bin[-\s]?app purchases?\s*[:：]\s*(없음|none\b|no\b)',
    caseSensitive: false,
  ),
  RegExp(r'인앱\s*(결제|구매)\s*(0(?![\d원])|[:：]?\s*없음)'),
  RegExp(r'\bno in[-\s]?app purchases?\b', caseSensitive: false),
  RegExp(r'アプリ内課金なし'),
];

// 구독을 판다고 적는 꼴.
final subscriptionSaleClaims = <RegExp>[
  RegExp(r'월간\s*자동\s*갱신\s*구독'),
  RegExp(r'구독\s*설정에서[^\n]*해지'),
  RegExp(r'\bauto[-\s]?renew(ing|able|s)?\s+subscription', caseSensitive: false),
  RegExp(r'\bsubscription settings\b', caseSensitive: false),
];

// 없어진 기능·혜택을 파는 꼴 (AI 요약 T-260804-062, 구독·쿠폰 T-260805-076).
final removedFeatureClaims = <RegExp>[
  RegExp(r'\bAI\s*(로|요약)'),
  RegExp(r'\bAI[-\s]summar', caseSensitive: false),
  RegExp(r'감사\s*쿠폰'),
  RegExp(r'메모요\s*프리미엄'),
];

// 말로 찾기(뜻으로 찾기)를 파는 꼴 — 스위치가 기본 OFF 일 때만 본다 (T-261103-001).
final semanticSearchClaims = <RegExp>[
  RegExp(r'말로\s*(검색|찾기)'),
  RegExp(r'뜻으로\s*찾기'),
  RegExp(r'\bsemantic search\b', caseSensitive: false),
];

String _read(String path) => File(path).readAsStringSync();

bool _isOldRecord(File file) {
  final lines = file.readAsLinesSync();
  return lines.isNotEmpty && lines.first.startsWith(oldRecordMarker);
}

List<File> _allStoreTextFiles() {
  final files = <File>[];
  for (final root in storeTextRoots) {
    final dir = Directory(root);
    if (!dir.existsSync()) continue;
    for (final entity in dir.listSync(recursive: true)) {
      if (entity is File &&
          (entity.path.endsWith('.md') || entity.path.endsWith('.txt'))) {
        files.add(entity);
      }
    }
  }
  files.sort((a, b) => a.path.compareTo(b.path));
  return files;
}

/// 제목에 「폐지 기록」이 든 절을 다음 같은·상위 제목 전까지 뺀다.
String withoutRetiredRecords(String markdown) {
  final out = <String>[];
  int? skipLevel;
  for (final line in markdown.split('\n')) {
    final heading = RegExp(r'^(#{1,6})\s').firstMatch(line);
    if (heading != null) {
      final level = heading.group(1)!.length;
      if (skipLevel != null && level <= skipLevel) skipLevel = null;
      if (skipLevel == null && line.contains('폐지 기록')) {
        skipLevel = level;
        continue;
      }
    }
    if (skipLevel == null) out.add(line);
  }
  return out.join('\n');
}

/// 지금 쓰는 소개 글 전체 (옛 기록 파일·폐지 기록 절 제외). 경로 → 본문.
Map<String, String> currentStoreTexts() => {
  for (final file in _allStoreTextFiles())
    if (!_isOldRecord(file))
      file.path: withoutRetiredRecords(file.readAsStringSync()),
};

/// 콘솔에 붙여 넣는 글만. 정본은 ```text 블록, fastlane·초안은 .txt 전체.
Map<String, String> consoleTexts() {
  final texts = <String, String>{};
  final canonical = withoutRetiredRecords(_read(canonicalPath));
  final blocks = RegExp(
    r'```text\n([\s\S]*?)```',
  ).allMatches(canonical).map((m) => m.group(1)!).join('\n');
  texts[canonicalPath] = blocks;
  for (final file in _allStoreTextFiles()) {
    if (file.path.endsWith('.txt') && !_isOldRecord(file)) {
      texts[file.path] = file.readAsStringSync();
    }
  }
  return texts;
}

/// 걸린 줄을 「경로: 줄」로 모은다.
List<String> findClaims(Map<String, String> texts, List<RegExp> patterns) {
  final hits = <String>[];
  texts.forEach((path, text) {
    for (final line in text.split('\n')) {
      if (patterns.any((p) => p.hasMatch(line))) {
        hits.add('$path: ${line.trim()}');
      }
    }
  });
  return hits;
}

bool _dependsOn(String package) => RegExp(
  '^\\s+$package:',
  multiLine: true,
).hasMatch(_read('pubspec.yaml'));

/// lib/ 에 premium_monthly 를 스토어에 묻거나 사는 코드가 있는지.
/// 권한 모델의 상수(premium_entitlement.dart)처럼 파는 길이 아닌 언급은 세지 않는다.
bool _sellsPremiumMonthly() {
  final storeCall = RegExp(
    r'\b(queryProductDetails|buyNonConsumable|buyConsumable)\s*\(|PurchaseParam\s*\(',
  );
  for (final entity in Directory('lib').listSync(recursive: true)) {
    if (entity is! File || !entity.path.endsWith('.dart')) continue;
    final code = entity
        .readAsLinesSync()
        .where((line) => !line.trimLeft().startsWith('//'))
        .map((line) => line.replaceFirst(RegExp(r'\s//.*$'), ''))
        .join('\n');
    final mentionsPremium =
        code.contains('premium_monthly') || code.contains('premiumProductId');
    if (storeCall.hasMatch(code) && mentionsPremium) return true;
  }
  return false;
}

bool _semanticSearchOffByDefault() => RegExp(
  r"'MEMOYO_SEMANTIC_SEARCH',\s*defaultValue:\s*false",
).hasMatch(_read('lib/features/memos/semantic_search_availability.dart'));

void main() {
  test('꼴은 거짓 신고만 걸고 맞는 문장은 걸지 않는다', () {
    bool any(List<RegExp> patterns, String s) =>
        patterns.any((p) => p.hasMatch(s));

    for (final bad in [
      '광고 없는 깔끔한 메모장',
      '· 광고 0, 인앱결제 0',
      '광고 없음',
      '광고·계정 없음',
      '광고 포함 여부: 아니오',
      'Ad-free notepad',
      'Contains ads: No',
    ]) {
      expect(any(adFreeClaims, bad), isTrue, reason: '「$bad」를 못 잡았다');
    }
    for (final ok in [
      '광고 제거를 사면 광고 없이 쓸 수 있어요.',
      '앱은 무료이며 화면 아래에 배너 광고가 표시됩니다.',
      '광고를 없애고 싶다면 앱 안에서 광고 제거를 한 번만 구매하면 됩니다.',
      'To remove ads, just make a one-time Remove Ads purchase inside the app.',
      '- Google Play 「광고 포함」: 예',
    ]) {
      expect(any(adFreeClaims, ok), isFalse, reason: '맞는 문장 「$ok」를 잡았다');
    }

    for (final bad in ['인앱결제 0', 'In-App Purchase: 없음', '인앱 구매 없음']) {
      expect(any(noPurchaseClaims, bad), isTrue, reason: '「$bad」를 못 잡았다');
    }
    for (final ok in [
      '- 인앱결제: 비소모성 `remove_ads` **1종뿐**',
      '한 번 결제로 끝나며 반복 청구나 자동 갱신이 없습니다.',
      'It is a single payment, with no recurring charges and no auto-renewal.',
    ]) {
      expect(any(noPurchaseClaims, ok), isFalse, reason: '맞는 문장 「$ok」를 잡았다');
      expect(
        any(subscriptionSaleClaims, ok),
        isFalse,
        reason: '맞는 문장 「$ok」를 구독으로 잡았다',
      );
    }

    expect(
      any(subscriptionSaleClaims, '메모요 프리미엄은 월간 자동 갱신 구독입니다.'),
      isTrue,
    );
    expect(
      any(subscriptionSaleClaims, 'Google Play 구독 설정에서 언제든 관리하거나 해지할 수 있고'),
      isTrue,
    );
  });

  test('폐지 기록 절은 다음 같은·상위 제목 전까지 빠진다', () {
    const md =
        '## 인앱결제\n- remove_ads\n### 폐지 기록 — premium_monthly\n'
        '- 월간 자동 갱신 구독\n## 스크린샷\n- 남는 줄';
    final stripped = withoutRetiredRecords(md);
    expect(stripped.contains('월간 자동 갱신 구독'), isFalse);
    expect(stripped.contains('remove_ads'), isTrue);
    expect(stripped.contains('남는 줄'), isTrue);
  });

  test('지금 쓰는 소개 글을 실제로 읽는다 (빈 검사 금지)', () {
    final texts = currentStoreTexts();
    expect(texts.keys, contains(canonicalPath));
    expect(
      texts.keys.where((p) => p.startsWith('fastlane/metadata/')),
      isNotEmpty,
    );
    expect(consoleTexts()[canonicalPath], isNotEmpty);
  });

  test('옛 기록 표시는 지금 글(정본)을 가리킨다', () {
    for (final file in _allStoreTextFiles().where(_isOldRecord)) {
      expect(
        file.readAsLinesSync().first,
        contains('지금 글 = $canonicalPath'),
        reason: '${file.path} 의 옛 기록 표시',
      );
    }
  });

  test('광고 SDK 가 있으면 소개 글에 광고가 없다고 적지 않는다', () {
    if (!_dependsOn('google_mobile_ads')) return;
    final hits = findClaims(currentStoreTexts(), adFreeClaims);
    expect(hits, isEmpty, reason: '앱에 광고가 있는데 없다고 적었다:\n${hits.join('\n')}');
  });

  test('광고 SDK 가 있으면 정본에 Play 「광고 포함: 예」를 적는다', () {
    if (!_dependsOn('google_mobile_ads')) return;
    expect(
      RegExp(r'광고 포함」?\s*[:：]\s*예').hasMatch(_read(canonicalPath)),
      isTrue,
      reason: '$canonicalPath 에 Play 「광고 포함」 값이 없다',
    );
  });

  test('인앱결제가 있으면 소개 글에 인앱결제가 없다고 적지 않는다', () {
    if (!_dependsOn('in_app_purchase')) return;
    final hits = findClaims(currentStoreTexts(), noPurchaseClaims);
    expect(
      hits,
      isEmpty,
      reason: '앱에 인앱결제가 있는데 없다고 적었다:\n${hits.join('\n')}',
    );
  });

  test('구독 판매 코드가 없으면 콘솔 글에서 구독을 팔지 않는다', () {
    if (_sellsPremiumMonthly()) return;
    final hits = findClaims(consoleTexts(), subscriptionSaleClaims);
    expect(
      hits,
      isEmpty,
      reason: 'lib/ 에 premium_monthly 판매 코드가 없는데 구독을 판다:\n${hits.join('\n')}',
    );
  });

  test('없어진 기능·혜택을 콘솔 글에서 팔지 않는다', () {
    final patterns = [
      ...removedFeatureClaims,
      if (_semanticSearchOffByDefault()) ...semanticSearchClaims,
    ];
    final hits = findClaims(consoleTexts(), patterns);
    expect(hits, isEmpty, reason: '없어진 기능을 판다:\n${hits.join('\n')}');
  });
}
