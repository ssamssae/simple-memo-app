import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';

import '../features/memos/services/mini_lm_model_manifest.dart';
import '../services/settings_service.dart';

class AppStrings {
  const AppStrings._(this.languageCode, {this.isWeb = kIsWeb});

  final String languageCode;

  /// 웹판(memo.kangdaejong.com)은 메모를 서버(D1)에 저장한다(T-261220-121).
  final bool isWeb;

  static const supportedLanguageCodes = ['ko', 'en'];

  static AppStrings of(BuildContext context) =>
      fromCode(SettingsService.instance.languageCode.value);

  static AppStrings fromCode(String code, {bool isWeb = kIsWeb}) =>
      AppStrings._(code == 'en' ? 'en' : 'ko', isWeb: isWeb);

  bool get isEnglish => languageCode == 'en';

  String get appName => isEnglish ? 'Memoyo' : '메모요';
  String get settings => isEnglish ? 'Settings' : '설정';
  String get memoTab => isEnglish ? 'Memo' : '메모';
  String get favoritesSection => isEnglish ? 'Favorites' : '즐겨찾기';
  String get newMemoTab => isEnglish ? 'New' : '새메모';
  String get fontSize => isEnglish ? 'Text size' : '글자 크기';
  String get memoBodySize => isEnglish ? 'Memo body size' : '메모 본문 크기';
  String get fontSizeDefault => isEnglish ? 'Default' : '기본값';
  String get language => isEnglish ? 'Language' : '언어';
  String get korean => isEnglish ? 'Korean' : '한국어';
  String get english => 'English';
  String get helpFaq => isEnglish ? 'Help & FAQ' : '도움말 / FAQ';
  String get rateApp => isEnglish ? 'Rate this app' : '앱 평가하기';
  String get sendFeedback => isEnglish ? 'Send feedback' : '피드백 보내기';
  String get removeAdsDone => isEnglish ? 'Ads removed' : '광고 제거됨';
  String get thanksForUsing =>
      isEnglish ? 'Thanks for using Memoyo' : '이용해 주셔서 감사합니다';
  String get removeAds => isEnglish ? 'Remove ads' : '광고 제거';
  String get removeAdsPrepared => isEnglish ? 'Preparing product' : '상품 준비중';
  String get removeAdsOneTime =>
      isEnglish ? 'Remove banner ads with one purchase' : '한 번 결제로 배너 광고 제거';
  // ★구독(premium_monthly) 판매 문구 전량 삭제 — T-260805-076.
  //   지운 것 = premiumTitle/Subtitle/Active/Expires/PaywallTitle/PaywallBody/
  //   Subscribe/Price/StorePriceFallback/Prepared/Restore. 삭제 시점 호출처 0곳이었다.
  //   ★남겨 두지 않은 이유 = 이 getter 들이 「월 ₩1,900」을 문자열로 들고 있었다.
  //   상품이 없는데 가격 문구가 코드에 남아 있으면, 화면에 한 줄 붙이는 것만으로
  //   팔지 않는 물건이 되살아난다. 되살리려면 상품 등록이 먼저다.

  // T-260719-018: 온디바이스 모델 설치 진행/실패 피드백 (신규 문구 — 기존 문구 이관은 T-260719-019)
  String get minilmPreparingDownload =>
      isEnglish ? 'Preparing download…' : '다운로드 준비 중…';
  String get minilmInstallFailedNetwork => isEnglish
      ? 'Install failed: network interrupted · Tap to retry'
      : '설치 실패: 네트워크 중단 · 다시 시도';
  String get minilmInstallFailedVerify => isEnglish
      ? 'Install failed: model verification (SHA-256) failed · Tap to retry'
      : '설치 실패: 모델 검증(SHA-256) 실패 · 다시 시도';
  String get minilmInstallFailedStorage => isEnglish
      ? 'Install failed: not enough storage · Tap to retry'
      : '설치 실패: 저장 공간 부족 · 다시 시도';
  String get minilmInstallFailedGeneric =>
      isEnglish ? 'Install failed · Tap to retry' : '설치 실패 · 다시 시도';
  // ★premiumCouponNote / premiumTermsNote 삭제 — T-260805-076. 둘 다 결제화면 전용이었고
  //   그 화면이 사라져 호출처가 0곳이었다. TermsNote 는 「매월 자동 갱신」을 말하는데
  //   자동갱신 상품 자체가 없어졌으므로 남기면 거짓 고지가 된다.
  String get restorePurchases => isEnglish ? 'Restore purchases' : '구매 복원';
  String get backupRestore => isEnglish ? 'Backup & restore' : '백업 & 복원';
  String get trash => isEnglish ? 'Trash' : '휴지통';
  String get terms => isEnglish ? 'Terms of service' : '이용약관';
  String get privacy => isEnglish ? 'Privacy policy' : '개인정보처리방침';
  String get storeUnavailable =>
      isEnglish ? 'Cannot open the store' : '스토어를 열 수 없습니다';
  String get mailUnavailable =>
      isEnglish ? 'Cannot open a mail app' : '메일 앱을 열 수 없습니다';
  String get productUnavailable => isEnglish
      ? 'The product is not ready. Please try again later.'
      : '지금은 상품을 준비 중이에요. 잠시 후 다시 시도해주세요.';
  String get restoringPurchases =>
      isEnglish ? 'Restoring purchases' : '구매 내역을 복원하고 있어요.';
  // 광고 제거 구매·복원 결과 스낵바 (T-261206-017).
  String get removeAdsPurchased =>
      isEnglish ? 'Ads are removed. Thank you!' : '광고를 제거했어요. 고마워요';
  String get removeAdsRestored =>
      isEnglish ? 'Ad removal restored' : '광고 제거를 복원했어요';
  String get nothingToRestore =>
      isEnglish ? 'No purchases to restore' : '복원할 구매가 없어요';
  String get removeAdsCanceled => isEnglish ? 'Purchase canceled' : '구매를 취소했어요';
  String get removeAdsFailed => isEnglish
      ? 'Purchase failed. Please try again later.'
      : '구매하지 못했어요. 잠시 뒤 다시 해 주세요';
  String get removeAdsPending => isEnglish
      ? 'Waiting for payment approval. Ads will disappear once approved.'
      : '결제 승인을 기다리고 있어요. 승인되면 광고가 사라져요';
  String get feedbackSubject => isEnglish ? '[Memoyo feedback]' : '[메모요 피드백]';
  String feedbackBody(String version, String buildNumber) => isEnglish
      ? '\n\n\n----------\nApp: Memoyo $version+$buildNumber\n(Please write your feedback above.)'
      : '\n\n\n──────────\n앱: 메모요 $version+$buildNumber\n(위에 피드백을 적어주세요)';

  String get onboardingStartTitle =>
      isEnglish ? 'Start with Memoyo' : '메모요 시작하기';
  String get onboardingQuickTitle =>
      isEnglish ? 'Capture notes quickly' : '빠르게 메모';
  String get onboardingQuickBody => isWeb
      ? (isEnglish
          ? 'Open the New tab, write, and save. On the web, your notes are stored on the server.'
          : '새메모 탭에서 바로 쓰고 저장하세요. 웹판 메모는 서버에 보관됩니다.')
      : (isEnglish
          ? 'Open the New tab, write, and save. Your notes stay on this device.'
          : '새메모 탭에서 바로 쓰고 저장하세요. 메모는 이 기기에 보관됩니다.');
  String get onboardingFindTitle => isEnglish ? 'Find and organize' : '찾고 정리하기';
  String get onboardingFindBody => isEnglish
      ? 'Search notes, mark favorites, and use Trash when you need to recover deleted notes.'
      : '검색으로 메모를 찾고, 즐겨찾기와 휴지통으로 안전하게 정리하세요.';
  String get onboardingBackupTitle =>
      isEnglish ? 'Backup and get help' : '백업과 도움말';
  String get onboardingBackupBody => isEnglish
      ? 'Use Settings for Drive backup, language, legal documents, app rating, and Help.'
      : '설정에서 Drive 백업, 언어, 정책 문서, 앱 평가, 도움말을 확인할 수 있어요.';
  String get next => isEnglish ? 'Next' : '다음';
  String get getStarted => isEnglish ? 'Get started' : '시작하기';
  String get skip => isEnglish ? 'Skip' : '건너뛰기';

  String get helpStorageQuestion =>
      isEnglish ? 'Where are my notes stored?' : '메모는 어디에 저장되나요?';
  String get helpStorageAnswer => isWeb
      ? (isEnglish
          ? 'On the web, notes are stored on the server, not on this device.'
          : '웹판 메모는 이 기기가 아니라 서버에 저장됩니다.')
      : (isEnglish
          ? 'Notes are stored locally on your device. If you use Drive backup, the backup file is saved to your own Google Drive.'
          : '메모는 기본적으로 이 기기에 저장됩니다. Drive 백업을 사용하면 백업 파일은 본인 Google Drive에 저장됩니다.');
  String get helpBackupQuestion =>
      isEnglish ? 'How do I back up notes?' : '백업은 어떻게 하나요?';
  String get helpBackupAnswer => isEnglish
      ? 'Open Settings > Backup & restore, then choose Backup now.'
      : '설정 > 백업 & 복원에서 지금 백업을 누르면 됩니다.';
  String get helpDeleteQuestion =>
      isEnglish ? 'Can I recover deleted notes?' : '삭제한 메모를 복구할 수 있나요?';
  String get helpDeleteAnswer => isEnglish
      ? 'Deleted notes stay in Trash until you restore them, delete one, or empty Trash. Nothing is removed automatically.'
      : '삭제한 메모는 휴지통에 보관됩니다. 복구하거나 직접 영구 삭제·비우기 전까지 자동으로 지워지지 않습니다.';
  String get helpFeedbackQuestion =>
      isEnglish ? 'How can I send feedback?' : '피드백은 어떻게 보내나요?';
  String get helpFeedbackAnswer => isEnglish
      ? 'Use Settings > Send feedback to open an email draft with app version details.'
      : '설정 > 피드백 보내기를 누르면 앱 버전 정보가 포함된 메일 초안이 열립니다.';

  // ---- T-260719-019 영어 로케일 한글 잔존 전수 이관 ----
  // 공용 액션
  String get cancel => isEnglish ? 'Cancel' : '취소';
  String get delete => isEnglish ? 'Delete' : '삭제';
  String get save => isEnglish ? 'Save' : '저장';
  String get back => isEnglish ? 'Back' : '뒤로';
  String get share => isEnglish ? 'Share' : '공유';
  String get edit => isEnglish ? 'Edit' : '편집';
  String get install => isEnglish ? 'Install' : '설치';
  String get search => isEnglish ? 'Search' : '검색';
  String get undo => isEnglish ? 'Undo' : '되돌리기';

  // T-261112-052 할 일 탭
  String get todoTab => isEnglish ? 'To-do' : '할 일';
  String get todoTitle => isEnglish ? 'To-do' : '할 일';
  String get todoEmpty => isEnglish
      ? 'No to-dos yet.\nTap + to add one.'
      : '아직 할 일이 없어요.\n오른쪽 아래 + 를 눌러 추가해 보세요.';
  String get todoTitleHint => isEnglish ? 'New to-do' : '새 할 일';
  String get todoNoteHint => isEnglish ? 'Notes' : '메모';
  String todoDoneSection(int n) => isEnglish ? 'Completed $n' : '완료 $n개';
  String get todoClearDone => isEnglish ? 'Clear completed' : '완료 비우기';
  String get todoDeleted => isEnglish ? 'To-do deleted' : '할 일을 지웠어요';
  String todoClearedDone(int n) =>
      isEnglish ? 'Cleared $n completed' : '완료 $n개를 지웠어요';
  String get todoAdd => isEnglish ? 'Add to-do' : '할 일 추가';
  String importedTodos(int n) =>
      isEnglish ? 'Imported $n to-dos' : '할 일 $n개를 가져왔어요';
  String get todoLoadFailed => isEnglish
      ? 'Could not read saved to-dos. Changes will not be saved.'
      : '저장된 할 일을 읽지 못했어요. 바꾼 내용은 저장하지 않아요.';
  String get undoSpaced => isEnglish ? 'Undo' : '실행 취소';

  // T-261113-024 메모 왼쪽 체크 칸 + 완료 탭(할 일 탭 대체)
  String get doneTab => isEnglish ? 'Done' : '완료';
  String doneCount(int n) => isEnglish ? 'Completed $n' : '완료 $n개';
  String get clearDone => isEnglish ? 'Clear completed' : '완료 비우기';
  String get doneEmptyHint => isEnglish
      ? 'No completed memos yet.\nTap the box next to a memo to move it here.'
      : '아직 완료한 메모가 없어요.\n메모 왼쪽 네모를 누르면 여기로 와요.';
  String doneMovedToTrash(int n) => isEnglish
      ? 'Moved $n completed ${n == 1 ? 'memo' : 'memos'} to Trash'
      : '완료 $n개를 휴지통으로 옮겼어요';

  // T-261113-028 완료 탭 「편집」 → 고른 완료 메모만 비우기. 0개면 숫자 없이(누를 수 없음).
  String clearSelected(int n) => isEnglish
      ? (n == 0 ? 'Clear selected' : 'Clear selected ($n)')
      : (n == 0 ? '선택 비우기' : '선택 비우기 ($n)');
  static const _monthsEn = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  /// 완료 탭 줄 오른쪽의 작은 완료 날짜. 올해면 「11월 13일」, 다른 해면 짧은 숫자.
  String doneDate(DateTime d, {required DateTime now}) {
    if (d.year != now.year) {
      return isEnglish
          ? '${d.month}/${d.day}/${(d.year % 100).toString().padLeft(2, '0')}'
          : '${d.year}.${d.month}.${d.day}';
    }
    return isEnglish
        ? '${_monthsEn[d.month - 1]} ${d.day}'
        : '${d.month}월 ${d.day}일';
  }

  // 백업 & 복원 화면
  String get noMemosToExport =>
      isEnglish ? 'No memos to export' : '내보낼 메모가 없습니다';
  String get driveBackupStarting =>
      isEnglish ? 'Starting Drive backup' : 'Drive 백업을 시작합니다';
  String get driveSaved => isEnglish ? 'Saved to Drive' : 'Drive 에 저장됐어요';
  String get openMemoyoFolder =>
      isEnglish ? 'Open Memoyo folder' : 'Memoyo 폴더 열기';
  String get checkInternet =>
      isEnglish ? 'Check your internet connection' : '인터넷 연결을 확인해주세요';
  String get drivePermissionNeeded =>
      isEnglish ? 'Drive permission is required' : 'Drive 권한이 필요해요';
  String get driveQuotaExceeded =>
      isEnglish ? 'Not enough Drive storage' : 'Drive 용량이 부족해요';
  // 알 수 없는 오류의 원문(영어 예외)은 알림에 넣지 않는다 — 기록에만 남긴다(T-261206-036).
  String get driveBackupFailed => isEnglish
      ? 'Drive backup failed. Please try again later.'
      : 'Drive 백업에 실패했어요. 잠시 뒤 다시 해 주세요';
  String get driveImportLabel => isEnglish ? 'Drive import' : 'Drive 가져오기';
  String get driveBackupLabel => isEnglish ? 'Drive backup' : 'Drive 백업';
  String actionFailed(String label) => isEnglish
      ? '$label failed. Please try again later.'
      : '$label에 실패했어요. 잠시 뒤 다시 해 주세요';
  String actionDone(String label) => isEnglish ? '$label done' : '$label 완료';
  String get noBackupFileOnDrive =>
      isEnglish ? 'No backup file on Drive' : 'Drive 에 백업 파일이 없어요';
  String get noMemosToImport =>
      isEnglish ? 'No memos to import' : '가져올 메모가 없습니다';
  String importedMemos(int incoming, int total) => isEnglish
      ? 'Imported $incoming memos (total $total)'
      : '메모 $incoming개 가져왔습니다 (전체 $total개)';
  String get invalidBackupFile =>
      isEnglish ? 'Not a valid Memoyo backup file' : '올바른 메모요 백업 파일이 아닙니다';
  String restoredPrevious(int count) =>
      isEnglish ? 'Restored previous $count memos' : '이전 메모 $count개로 되돌렸습니다';
  String get driveBackupChoose =>
      isEnglish ? 'Choose Drive backup' : 'Drive 백업 선택';
  String get neverBackedUp => isEnglish ? 'No backup yet' : '아직 백업한 적 없어요';
  String lastBackupAt(String stamp) =>
      isEnglish ? 'Last backup: $stamp' : '마지막 백업: $stamp';
  String get backupIntro => isEnglish
      ? 'Back up memos and photos safely\nand restore them when needed.'
      : '메모와 사진을 안전하게 백업하고,\n필요할 때 다시 복원할 수 있어요.';
  String backupTarget(int count) => isEnglish
      ? 'Backup target: $count active memos (Trash excluded)'
      : '백업 대상: 활성 메모 $count개 (휴지통 제외)';
  String get backingUp => isEnglish ? 'Backing up…' : '백업 중…';
  String get backupNow => isEnglish ? 'Back up now' : '지금 백업';
  String get restoring => isEnglish ? 'Restoring…' : '복원 중…';
  String get restore => isEnglish ? 'Restore' : '복원';

  // 백업 기본 = 로그인 없이(아이폰 iCloud·안드로이드 파일), Drive 는 폰을 바꿀 때 추천 (T-261116-041)
  String get icloudTitle =>
      isEnglish ? 'Back up to iCloud (no sign-in)' : 'iCloud에 백업 (로그인 없이)';
  String get icloudNotice => isEnglish
      ? 'Saves memos and photos to the iCloud account on this device. Restore them on a new iPhone or iPad with the same Apple Account. The latest 5 backups are kept.'
      : '이 기기에 로그인된 iCloud에 메모와 사진을 저장해요. 같은 Apple 계정의 새 아이폰·아이패드에서 복원할 수 있어요. 최근 백업 5개를 보관해요.';
  String get backupToICloud => isEnglish ? 'Back up to iCloud' : 'iCloud에 백업';
  String get restoreFromICloud =>
      isEnglish ? 'Restore from iCloud' : 'iCloud에서 복원';
  String get icloudSaved => isEnglish ? 'Backed up to iCloud' : 'iCloud에 백업했어요';
  String get icloudEmpty =>
      isEnglish ? 'No Memoyo backup in iCloud' : 'iCloud에 메모요 백업이 없어요';
  String get icloudUnavailable => isEnglish
      ? 'iCloud is unavailable. Sign in to your Apple Account in Settings, turn on iCloud Drive, and try again.'
      : 'iCloud를 쓸 수 없어요. 설정에서 Apple 계정에 로그인하고 iCloud Drive를 켠 뒤 다시 시도해 주세요.';
  String get icloudFailed => isEnglish
      ? 'Could not finish the iCloud backup or restore. Check iCloud Drive and storage, then try again.'
      : 'iCloud 백업·복원을 끝내지 못했어요. iCloud Drive와 저장 공간을 확인한 뒤 다시 시도해 주세요.';
  String get icloudBackupChoose =>
      isEnglish ? 'Choose iCloud backup' : 'iCloud 백업 선택';
  String get backupListLoading => isEnglish ? 'Loading…' : '불러오는 중';
  String get backupListFailed =>
      isEnglish ? "Couldn't load the backup list" : '목록을 불러오지 못했어요';
  String get tryAgain => isEnglish ? 'Try again' : '다시 시도';
  String get noBackupsYet => isEnglish ? 'No backups yet' : '아직 백업이 없어요';
  String get deleteBackupConfirm => isEnglish
      ? 'Delete this backup? This cannot be undone.'
      : '이 백업을 지울까요? 지우면 되돌릴 수 없어요.';
  String get deleteThisBackup => isEnglish ? 'Delete' : '지우기';
  String get showDriveBackupList =>
      isEnglish ? 'Show Drive backups' : 'Drive 백업 목록 보기';

  /// 백업 파일 크기. KB = 1000, MB = 1000² (모델 용량 문구와 같은 십진).
  String backupFileSize(int bytes) {
    if (bytes < 0) bytes = 0;
    const kb = 1000;
    const mb = 1000 * 1000;
    String number(double value) {
      if (value >= 10) return value.round().toString();
      final text = value.toStringAsFixed(1);
      return text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
    }

    if (bytes >= mb) return '${number(bytes / mb)} MB';
    final value = bytes / kb;
    if (bytes > 0 && value < 0.1) return '0.1 KB';
    return '${number(value)} KB';
  }

  String get fileBackupTitle =>
      isEnglish ? 'Back up to a file (no sign-in)' : '로그인 없이 파일로 백업';
  String get fileBackupNotice => isEnglish
      ? 'Saves memos and photos as one backup file (.zip) without signing in. Keep it on your phone or anywhere you like, and restore from it later.'
      : '로그인 없이 메모와 사진을 백업 파일(.zip) 하나로 저장해요. 폰이나 원하는 곳에 두면 나중에 이 파일로 복원할 수 있어요.';
  String get moveDeviceHint => isEnglish
      ? 'Changing phones or moving between iPhone and Android? We recommend Google Drive below.'
      : '폰을 바꾸거나 아이폰 ↔ 안드로이드로 옮길 때는 아래 Google Drive를 추천해요.';
  String get moveDeviceTitle => isEnglish
      ? 'Recommended when changing phones: Google Drive'
      : '폰을 바꿀 때 추천: Google Drive';
  String get moveDeviceNotice => isEnglish
      ? 'Use this when you change phones or move memos between iPhone and Android. Sign in with the same Google account on both phones.'
      : '폰을 바꾸거나 아이폰과 안드로이드 사이에서 메모를 옮길 때 쓰세요. 두 폰에서 같은 Google 계정으로 로그인하면 돼요.';
  String get switchGoogleAccount =>
      isEnglish ? 'Use a different Google account' : '다른 Google 계정 쓰기';
  String get googleAccountCleared => isEnglish
      ? "You'll choose a Google account again on your next Drive backup or restore."
      : '다음 Drive 백업·복원 때 Google 계정을 다시 골라요.';

  // 저장된 메모를 읽지 못했을 때 (T-261202-105). 새 문구는 한국어로만 둔다(과제 규칙).
  String get memoReadFailedTitle => '메모를 불러오지 못했어요';
  String get memoReadFailedBody =>
      '저장된 메모를 읽는 중에 문제가 생겼어요.\n'
      '기존 메모가 지워지지 않도록 원본을 따로 보관해 두었고, 지금은 저장을 잠시 멈췄어요.\n'
      '앱을 완전히 닫았다가 다시 열어 주세요. 그래도 같으면 「피드백 보내기」로 알려 주세요.';
  String get memoReadFailedSaveBlocked =>
      '메모를 불러오지 못해 지금은 저장하지 않았어요. 앱을 다시 열어 주세요.';
  String get memoReadFailedOk => '확인';

  // 웹 저장 (T-261215-176). 폰 화면은 이 문구를 쓰지 않는다.
  String get webSaveFailed => isEnglish
      ? 'Could not save to the server. Your writing is still on this screen.'
      : '서버에 저장하지 못했어요. 쓰던 글은 화면에 그대로 있어요.';
  String get webLoginExpiredTitle =>
      isEnglish ? 'Sign in again' : '다시 로그인해 주세요';
  String get webLoginExpiredBody => isEnglish
      ? 'Sign-in expired. Your writing is still here. Sign in again to save it.'
      : '로그인이 만료됐어요. 쓰던 글은 지우지 않았어요. 다시 로그인하면 저장할 수 있어요.';
  String get webConflictMarker =>
      isEnglish ? '(Conflict copy)' : '(충돌 사본)';
  String get webConflictKept => isEnglish
      ? 'The server copy was kept. Your writing was saved as "(Conflict copy)".'
      : '서버 글은 그대로 두고, 내 글은 「(충돌 사본)」으로 남겼어요.';

  // 메모 편집 화면
  String get redo => isEnglish ? 'Redo' : '다시실행';
  String get undoAction => isEnglish ? 'Undo' : '실행취소';
  String get whichAction =>
      isEnglish ? 'Which action would you like?' : '어떤 작업을 할까요?';
  String get enterContent =>
      isEnglish ? 'Please enter some content.' : '내용을 입력해주세요.';
  String get nothingToShare =>
      isEnglish ? 'Nothing to share.' : '공유할 내용이 없습니다.';
  String shareFailed(Object error) =>
      isEnglish ? 'Share failed: $error' : '공유 실패: $error';
  String get discardConfirmTitle =>
      isEnglish ? 'Discard changes?' : '취소하시겠습니까?';
  String get discardConfirmBody =>
      isEnglish ? 'Your edits will not be saved.' : '수정한 내용이 저장되지 않습니다.';
  String get keepEditing => isEnglish ? 'Keep editing' : '계속수정';
  String get editMemoTitle => isEnglish ? 'Edit memo' : '메모수정';
  String get newMemoTitle => isEnglish ? 'New memo' : '새메모';
  String get contentHint => isEnglish ? 'Type your memo...' : '내용을 입력하세요...';
  String get checklist => isEnglish ? 'Checklist' : '체크리스트';
  String get checklistMark => isEnglish ? 'Check item' : '할 일 체크';
  String checklistProgress(int done, int total) => '$done/$total';

  // 기기 내 뜻 검색 모델 (MiniLM) 행·다이얼로그
  String get miniLmTitle => isEnglish ? 'Semantic search' : '뜻 검색';
  String get miniLmChecking =>
      isEnglish ? 'Checking install status' : '설치 상태 확인 중';
  String get miniLmUnsupported =>
      isEnglish ? 'This device uses Gemini search' : '이 기기에서는 Gemini 검색을 사용합니다';
  // T-260811-015: 용량 표기 기준을 여기 한 곳에 고정한다 — MB = 10^6(십진), 올림.
  //   근거 ①다운로드 용량은 스토어·통신사 관행이 십진이다 ②올림이라 실제보다 작게
  //   안내하는 일이 없다. 종전 문구의 '124MB' 는 하드코딩이었고 매니페스트 합계
  //   123,481,449B 와 도출 관계가 끊겨 있었다 — 상수가 바뀌면 문구가 조용히 거짓말한다.
  //   ⇒ 설치 전·후·설치 안내가 모두 이 하나를 쓴다.
  static String get _downloadSizeLabel =>
      '${(MiniLmModelManifest.totalDownloadBytes / 1000000).ceil()}MB';

  /// 개별 파일용 — 합계와 달리 소수 1자리로 보여 준다(다이얼로그 전용).
  static String _fileSizeLabel(int bytes) =>
      '${(bytes / 1000000).toStringAsFixed(1)}MB';

  String get miniLmAbsent => isEnglish
      ? 'About $_downloadSizeLabel · Wi-Fi recommended · ${MiniLmModelManifest.license}'
      : '약 $_downloadSizeLabel · Wi-Fi 권장 · ${MiniLmModelManifest.license}';
  String miniLmDownloading(int percent) =>
      isEnglish ? 'Downloading $percent%' : '다운로드 중 $percent%';
  // 설정은 검색 상태를 요약한다. 모델명·라이선스는 상세에서 확인한다.
  //   ★이 라벨은 표시 전용이다. manifest 의 engineId 주석이 못박은 대로
  //    짧은 표시 라벨을 semanticEmbeddingModel 에 저장해서는 안 된다 — 여기서
  //    만든 문자열은 어떤 저장 경로로도 흘러가지 않는다(표시층 한정).
  String get miniLmReady => isEnglish
      ? 'Offline search ready · $_downloadSizeLabel'
      : '오프라인 검색 가능 · $_downloadSizeLabel';
  String get miniLmInsufficientSpace =>
      isEnglish ? 'Not enough storage · try again' : '저장 공간이 부족합니다 · 다시 시도';
  String get miniLmManifestInvalid =>
      isEnglish ? 'Model verification failed · try again' : '모델 검증 실패 · 다시 시도';
  String get miniLmInstallFailed =>
      isEnglish ? 'Install failed · try again' : '설치 실패 · 다시 시도';
  String get miniLmDeleteTooltip => isEnglish ? 'Delete model' : '모델 삭제';
  String get miniLmInstallTitle =>
      isEnglish ? 'Install semantic search model' : '뜻 검색 모델 설치';
  String get miniLmInstallBody => isEnglish
      ? 'Downloads the MiniLM model and tokenizer (about $_downloadSizeLabel). '
            'Wi-Fi is recommended, and you can delete it anytime in Settings. '
            'Files must pass the SHA-256 verification pinned in the app to be installed.'
      : 'MiniLM 모델과 토크나이저 약 $_downloadSizeLabel를 다운로드합니다. '
            'Wi-Fi 사용을 권장하며 설정에서 언제든 삭제할 수 있습니다. '
            '파일은 앱에 고정된 SHA-256 검증을 통과해야 설치됩니다.';
  String get miniLmDeleteTitle =>
      isEnglish ? 'Delete semantic search model' : '뜻 검색 모델 삭제';
  String get miniLmDeleteBody => isEnglish
      ? 'Deletes the model used for offline semantic search. '
            'Your memos are not deleted. You can reinstall the model anytime.'
      : '오프라인 뜻 검색에 사용하는 모델을 삭제합니다. '
            '기존 메모는 삭제되지 않습니다. 모델은 언제든 다시 설치할 수 있습니다.';

  // T-260811-015: 설치된 모델 상세. 서브타이틀 한 줄에 해시·revision 까지 넣으면
  //   읽을 수 없으므로 탭했을 때만 편다. 값은 전부 매니페스트 상수에서 온다.
  String get miniLmDetailsTitle => isEnglish ? 'Installed model' : '설치된 모델 정보';
  String get miniLmDetailsClose => isEnglish ? 'Close' : '닫기';

  /// sha256·revision 은 앞 12자·8자만 — 대조에는 충분하고 한 줄을 넘기지 않는다.
  String get miniLmDetailsBody {
    const m = MiniLmModelManifest.model;
    const t = MiniLmModelManifest.tokenizer;
    final revision = MiniLmModelManifest.revision.substring(0, 8);
    final modelHash = m.sha256.substring(0, 12);
    final tokenizerHash = t.sha256.substring(0, 12);
    if (isEnglish) {
      return 'MiniLM multilingual model · $_downloadSizeLabel\n\n'
          'Finds memos with similar meanings on this device, even with different wording.\n\n'
          'Repository\n${MiniLmModelManifest.repository}\n\n'
          'Revision\n$revision\n\n'
          'License\n${MiniLmModelManifest.license}\n\n'
          'Vectors\n${MiniLmModelManifest.dimensions} dimensions · '
          'up to ${MiniLmModelManifest.maxSequenceLength} tokens\n\n'
          'Files\n${m.name} · ${_fileSizeLabel(m.size)} · sha256 $modelHash\n'
          '${t.name} · ${_fileSizeLabel(t.size)} · sha256 $tokenizerHash';
    }
    return 'MiniLM 다국어 모델 · $_downloadSizeLabel\n\n'
        '표현이 달라도 뜻이 비슷한 메모를 기기에서 찾습니다.\n\n'
        '저장소\n${MiniLmModelManifest.repository}\n\n'
        '리비전\n$revision\n\n'
        '라이선스\n${MiniLmModelManifest.license}\n\n'
        '벡터\n${MiniLmModelManifest.dimensions}차원 · '
        '최대 ${MiniLmModelManifest.maxSequenceLength}토큰\n\n'
        '파일\n${m.name} · ${_fileSizeLabel(m.size)} · sha256 $modelHash\n'
        '${t.name} · ${_fileSizeLabel(t.size)} · sha256 $tokenizerHash';
  }

  // 메모 목록 화면
  String get deleteMemoTitle => isEnglish ? 'Delete memo' : '메모삭제';
  String deleteSelectedConfirm(int count) => isEnglish
      ? 'Delete the $count selected memos?'
      : '선택한 $count개 메모를 삭제하시겠습니까?';
  String get memoDeleted => isEnglish ? 'Memo deleted' : '메모를 삭제했습니다';
  String memosDeleted(int count) =>
      isEnglish ? 'Deleted $count memos' : '메모 $count개를 삭제했습니다';
  String deleteMemoConfirm(String firstLine) =>
      isEnglish ? 'Delete memo "$firstLine"?' : '"$firstLine" 메모를 삭제하시겠습니까?';
  String get deselectAll => isEnglish ? 'Deselect all' : '선택해제';
  String get selectAll => isEnglish ? 'Select all' : '전체선택';
  String deleteWithCount(int count) =>
      isEnglish ? 'Delete ($count)' : '삭제 ($count)';
  String get emptyMemoHint => isEnglish
      ? 'No memos yet.\nTap the New tab below to write your first memo.'
      : '아직 메모가 없어요.\n아래 새메모 탭을 눌러 첫 메모를 남겨보세요.';

  // 휴지통 화면
  String get memoRestored => isEnglish ? 'Memo restored' : '메모를 복구했습니다';
  String get keptInTrashHint =>
      isEnglish ? 'Kept until you empty Trash' : '비울 때까지 보관';
  String get restoreAction => isEnglish ? 'Restore' : '복구';
  String get purgeNow => isEnglish ? 'Delete permanently now' : '즉시 영구삭제';
  String get emptyTrashTitle => isEnglish ? 'Empty Trash' : '휴지통 비우기';
  String emptyTrashConfirm(int count) => isEnglish
      ? 'Permanently delete $count memos in Trash?\nThis cannot be undone.'
      : '휴지통의 $count개 메모를 영구 삭제하시겠습니까?\n이 작업은 되돌릴 수 없습니다.';
  String get emptyTrashAction => isEnglish ? 'Empty' : '비우기';
  String get trashEmptyHint => isEnglish
      ? 'Trash is empty.\nDeleted memos stay here until you empty Trash.'
      : '휴지통이 비어있습니다.\n삭제한 메모는 비울 때까지 보관됩니다.';

  // 검색 화면
  String get searchHint => isEnglish ? 'Search memos' : '메모 검색';
  String get clearTooltip => isEnglish ? 'Clear' : '지우기';
  String get keywordSearch => isEnglish ? 'Keyword search' : '일반 검색';
  String get semanticSearch => isEnglish ? 'Semantic search' : '뜻으로 찾기';
  String get searchPrompt =>
      isEnglish ? 'Search your memo content.' : '메모 내용을 검색해 보세요.';
  String noSearchResults(String query) => isEnglish
      ? 'No results for "$query".\nTry a different search term.'
      : '"$query" 검색 결과가 없어요\n다른 검색어로 찾아보세요';
  String get semanticFallbackNotice => isEnglish
      ? 'Semantic search is unavailable — showing keyword results.'
      : '뜻 검색을 사용할 수 없어 일반 검색으로 표시 중입니다.';
  String memoResults(int count) => isEnglish ? 'Memos ($count)' : '메모 $count개';

  // 설정 화면 (테마·폰트 미리보기)
  String get fontSample => isEnglish ? 'A' : '가';
  String get theme => isEnglish ? 'Theme' : '테마';
  String get themeSystem => isEnglish ? 'System' : '시스템';
  String get themeLight => isEnglish ? 'Light' : '라이트';
  String get themeDark => isEnglish ? 'Dark' : '다크';

  // 프리미엄 paywall 기능 라벨
  //   ※ AI 요약 라벨은 T-260804-078 에서 제거했다 — 기능이 T-260804-062 로 사라졌는데
  //     결제화면만 계속 팔고 있었다. 되살리려면 기능이 먼저다.
  // ★premiumFeatureSemanticSearch / premiumFeatureAdFree 삭제 — T-260805-076.
  //   구독 혜택 목록이었고 결제화면에서만 쓰였다. 광고 숨김은 이제 구독 기간이 아니라
  //   광고제거 단품(remove_ads)이 주는 것이라, 문구를 옮기지 않고 지운다.

  // 기타
  String get madeBy => isEnglish ? 'Minus Beta Studio' : '마이너스베타스튜디오';
  String versionLine(String version) =>
      isEnglish ? 'v$version · Minus Beta Studio' : 'v$version · 마이너스베타스튜디오';
  String get docLoadFailed =>
      isEnglish ? 'Could not load the document' : '문서를 불러올 수 없습니다';
  String get untitledMemo => isEnglish ? 'New memo' : '새 메모';

  // 메모 이미지 첨부 (T-260829-022)
  String get addPhoto => isEnglish ? 'Add photo' : '사진 추가';
  String get fromGallery => isEnglish ? 'Photo library' : '사진첩';
  String get fromCamera => isEnglish ? 'Camera' : '카메라';
  String get pasteImage => isEnglish ? 'Paste' : '붙여넣기';
  String get noImageInClipboard => isEnglish
      ? 'No image in clipboard, or paste was not allowed'
      : '클립보드에 사진이 없거나 붙여넣기가 허용되지 않았어요';
  String get cameraPermissionDenied => isEnglish
      ? 'Allow camera access in Settings to take a photo'
      : '사진을 찍으려면 설정에서 카메라 권한을 허용해 주세요';
  String get photoLimitReached =>
      isEnglish ? 'Up to 10 photos per memo' : '사진은 메모당 최대 10장까지예요';
  String get photoAttachFailed =>
      isEnglish ? "Couldn't add the photo" : '사진을 추가하지 못했어요';
  // 공유 방식 선택 (Android 전용 — 카카오톡 등이 사진과 함께 온 글을 버린다, 아니키 S24 2026-08-30)
  String get shareModeTitle => isEnglish ? 'Share as' : '어떻게 공유할까요?';
  String get shareModeHint => isEnglish
      ? 'Some apps (e.g. KakaoTalk) drop the text when photos are attached. Send text and photos separately for those.'
      : '카카오톡 등 일부 앱은 사진과 함께 보낸 글을 빼고 받아요. 그럴 땐 글만·사진만 따로 보내 주세요.';
  String get shareBoth => isEnglish ? 'Text + photos' : '글과 사진 함께';
  String get shareTextOnly => isEnglish ? 'Text only' : '글만';
  String get sharePhotosOnly => isEnglish ? 'Photos only' : '사진만';
  String get saveToGallery => isEnglish ? 'Save to gallery' : '갤러리에 저장';
  String get savedToGallery => isEnglish ? 'Saved to gallery' : '갤러리에 저장했어요';
  String get saveToGalleryDenied => isEnglish
      ? 'Allow photo access in Settings to save'
      : '저장하려면 설정에서 사진 권한을 허용해 주세요';
  String get saveToGalleryFailed =>
      isEnglish ? "Couldn't save to gallery" : '갤러리에 저장하지 못했어요';
  String get deletePhotoConfirmTitle => isEnglish ? 'Delete photo' : '사진 삭제';
  String get deletePhotoConfirmBody =>
      isEnglish ? 'Delete this photo?' : '이 사진을 지울까요?';
  String get photosIncludedInBackup => isEnglish
      ? 'Backups include notes and photos. Older JSON backups can also be restored.'
      : '메모와 사진을 함께 백업합니다. 이전 JSON 백업도 복원할 수 있어요.';
  String get backupToFile => isEnglish ? 'Back up to file' : '파일로 백업';
  String get restoreFromFile => isEnglish ? 'Restore from file' : '파일에서 복원';
  String get backupFileSaved =>
      isEnglish ? 'Backup file saved' : '백업 파일을 저장했어요';
  String get backupPhotoUnavailable => isEnglish
      ? 'Some photos are missing or cannot be read. Check the attached photos and try again.'
      : '일부 사진을 찾거나 읽을 수 없어요. 첨부 사진을 확인한 뒤 다시 시도해 주세요.';
  String get backupTooLarge => isEnglish
      ? 'The backup is too large. Reduce the number or size of photos and try again.'
      : '백업이 너무 커요. 사진 수나 크기를 줄인 뒤 다시 시도해 주세요.';
  String get fileBackupFailed => isEnglish
      ? 'Could not save or restore the backup. Check storage space and file access.'
      : '백업 저장이나 복원에 실패했어요. 저장 공간과 파일 접근 권한을 확인해 주세요.';
  String get photoMissing => isEnglish ? 'Photo missing' : '사진 없음';
  String get attachedPhoto => isEnglish ? 'Attached photo' : '첨부 사진';
  String get photoViewerClose => isEnglish ? 'Close' : '닫기';
}
