import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simple_memo_app/l10n/app_strings.dart';
import 'package:simple_memo_app/models/memo.dart';
import 'package:simple_memo_app/screens/backup_restore_screen.dart';
import 'package:simple_memo_app/services/export_import_service.dart';
import 'package:simple_memo_app/services/memo_storage.dart';

// T-261206-031 — 이미 다 있는 메모만 든 백업을 가져오면 「메모 N개 가져왔습니다」와
// 되돌리기 단추 대신 「가져올 메모가 없습니다」만 보인다.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const miniLmChannel = MethodChannel('memoyo/minilm');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    messenger.setMockMethodCallHandler(miniLmChannel, (call) async {
      return switch (call.method) {
        'isSupported' => false,
        'close' => null,
        _ => throw PlatformException(
          code: 'UNEXPECTED_MINILM_TEST_CALL',
          message: call.method,
        ),
      };
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(miniLmChannel, null);
  });

  Memo active(String id) {
    final t = DateTime(2026, 6, 4, 12);
    return Memo(id: id, content: '활성 $id', createdAt: t, updatedAt: t);
  }

  testWidgets('이미 있는 메모만 든 백업 → 「가져올 메모가 없습니다」, 되돌리기 단추 없음', (tester) async {
    _tallView(tester);
    SharedPreferences.setMockInitialValues({
      'memos': Memo.encodeList([active('a'), active('b')]),
    });
    final strings = AppStrings.fromCode('ko');

    await tester.pumpWidget(
      MaterialApp(
        home: BackupRestoreScreen(
          pickBackupFile: () => ExportImportService.importFromSource(
            Memo.encodeList([active('a'), active('b')]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('파일에서 복원'));
    await tester.tap(find.text('파일에서 복원'));
    await tester.pumpAndSettle();

    expect(find.text(strings.noMemosToImport), findsOneWidget);
    expect(find.text(strings.importedMemos(2, 2)), findsNothing);
    expect(find.byType(SnackBarAction), findsNothing);
    expect(find.text(strings.undo), findsNothing);
    expect((await MemoStorage.loadMemos()).map((m) => m.id), ['a', 'b']);
  });
}

// 백업 화면 맨 위에 기본 칸이 있어 파일 단추가 아래에 있다 — 화면을 키워 모든 단추를 그린다.
void _tallView(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}
