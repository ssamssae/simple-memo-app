import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simple_memo_app/l10n/app_strings.dart';
import 'package:simple_memo_app/models/memo.dart';
import 'package:simple_memo_app/screens/backup_restore_screen.dart';
import 'package:simple_memo_app/services/drive_backup_service.dart';
import 'package:simple_memo_app/services/settings_service.dart';

// T-261206-036 — Drive 「알 수 없는 오류」 알림에 예외 원문(영어)을 넣지 않는다.
// 손님에게는 지금 언어 설정의 안내 한 줄만 보이고, 원문은 기록(debugPrint)에만 남는다.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const raw = 'DetailedApiRequestError(status: 500, message: Backend Error)';
  const rawWords = ['DetailedApiRequestError', 'Backend', 'status', '500'];

  Memo memo(String id) {
    final t = DateTime(2026, 12, 6, 9);
    return Memo(id: id, content: '메모 $id', createdAt: t, updatedAt: t);
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'memos': Memo.encodeList([memo('a')]),
    });
    SettingsService.instance.languageCode.value = 'ko';
  });

  tearDown(() {
    SettingsService.instance.languageCode.value = 'ko';
  });

  void expectOnlyNotice(WidgetTester tester, String expected) {
    final texts = _snackBarTexts(tester);
    expect(texts, [expected]);
    for (final word in rawWords) {
      expect(
        texts.single,
        isNot(contains(word)),
        reason: '알림 글에 예외 원문 「$word」가 없어야 한다',
      );
    }
  }

  testWidgets('한국어: 백업이 알 수 없는 오류면 원문 없이 안내 한 줄만 보인다', (tester) async {
    _tallView(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: BackupRestoreScreen(
          uploadBackup: (_) async => const DriveBackupUnknown(raw),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text(AppStrings.fromCode('ko').backupNow));
    await tester.pumpAndSettle();

    expectOnlyNotice(tester, 'Drive 백업에 실패했어요. 잠시 뒤 다시 해 주세요');
  });

  testWidgets('한국어: 가져오기 목록이 알 수 없는 오류면 원문 없이 안내 한 줄만 보인다', (tester) async {
    _tallView(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: BackupRestoreScreen(
          listBackups: () async =>
              const DriveBackupListFailure(DriveBackupUnknown(raw)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text(AppStrings.fromCode('ko').showDriveBackupList));
    await tester.pumpAndSettle();

    expectOnlyNotice(tester, 'Drive 가져오기에 실패했어요. 잠시 뒤 다시 해 주세요');
  });

  testWidgets('한국어: 백업 파일 받기가 알 수 없는 예외면 원문 없이 안내 한 줄만 보인다', (tester) async {
    _tallView(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: BackupRestoreScreen(
          listBackups: () async => const DriveBackupListSuccess([
            DriveBackupEntry(
              id: 'f1',
              name: 'memoyo-export-2026-12-06T09-00-00.zip',
            ),
          ]),
          downloadBackup: (_) async => throw Exception(raw),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text(AppStrings.fromCode('ko').showDriveBackupList));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('drive-restore-f1')));
    await tester.pumpAndSettle();

    expectOnlyNotice(tester, 'Drive 가져오기에 실패했어요. 잠시 뒤 다시 해 주세요');
  });

  testWidgets('영어 설정: 백업이 알 수 없는 오류면 원문 없이 영어 안내만 보인다', (tester) async {
    _tallView(tester);
    SettingsService.instance.languageCode.value = 'en';
    await tester.pumpWidget(
      MaterialApp(
        home: BackupRestoreScreen(
          uploadBackup: (_) async => const DriveBackupUnknown(raw),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text(AppStrings.fromCode('en').backupNow));
    await tester.pumpAndSettle();

    expectOnlyNotice(tester, 'Drive backup failed. Please try again later.');
  });

  testWidgets('영어 설정: 가져오기 목록이 알 수 없는 오류면 원문 없이 영어 안내만 보인다', (tester) async {
    _tallView(tester);
    SettingsService.instance.languageCode.value = 'en';
    await tester.pumpWidget(
      MaterialApp(
        home: BackupRestoreScreen(
          listBackups: () async =>
              const DriveBackupListFailure(DriveBackupUnknown(raw)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text(AppStrings.fromCode('en').showDriveBackupList));
    await tester.pumpAndSettle();

    expectOnlyNotice(tester, 'Drive import failed. Please try again later.');
  });
}

List<String> _snackBarTexts(WidgetTester tester) => tester
    .widgetList<Text>(
      find.descendant(of: find.byType(SnackBar), matching: find.byType(Text)),
    )
    .map((text) => text.data ?? '')
    .toList();

// 백업 화면 맨 위에 기본(로그인 없는) 칸이 있어 Drive 단추가 아래에 있다.
// 목록은 보이는 곳만 그리므로 화면을 키워 모든 단추를 그려 둔다.
void _tallView(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}
