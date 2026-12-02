import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simple_memo_app/l10n/app_strings.dart';
import 'package:simple_memo_app/models/memo.dart';
import 'package:simple_memo_app/screens/memo_list_screen.dart';
import 'package:simple_memo_app/services/memo_storage.dart';

/// T-261202-105 — 저장된 메모를 읽지 못하면 빈 목록으로 덮어쓰지 않는다.
/// 실패를 알리고(readFailed), 저장을 막고, 원본을 memos.bak 으로 따로 보관한다.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final t = DateTime(2026, 12, 1, 9);
  Memo memo(String id) =>
      Memo(id: id, content: '메모 $id', createdAt: t, updatedAt: t);

  Future<SharedPreferences> prefs() => SharedPreferences.getInstance();

  for (final broken in ['깨진 저장값', '{"not":"a list"}', '[1, 2]']) {
    test('읽지 못하면($broken) 실패를 알리고 저장을 막고 원본을 보관한다', () async {
      SharedPreferences.setMockInitialValues({'memos': broken});

      expect(await MemoStorage.loadMemos(), isEmpty);
      expect(MemoStorage.readFailed.value, isTrue);
      expect((await prefs()).getString(MemoStorage.backupKey), broken);

      // 예전에는 여기서 [새 메모 1개] 로 덮여 기존 메모가 전부 사라졌다.
      expect(await MemoStorage.saveMemos([memo('new')]), isFalse);
      expect((await prefs()).getString('memos'), broken);
    });
  }

  test('throwOnError 로 읽어도 실패가 기록되고 저장이 막힌다', () async {
    SharedPreferences.setMockInitialValues({'memos': '{broken'});
    await expectLater(
      MemoStorage.loadMemos(throwOnError: true),
      throwsFormatException,
    );
    expect(MemoStorage.readFailed.value, isTrue);
    expect(await MemoStorage.saveMemos([]), isFalse);
    expect((await prefs()).getString('memos'), '{broken');
  });

  test('한 번 실패하면 앱을 다시 켤 때까지 다시 읽혀도 저장을 막는다', () async {
    SharedPreferences.setMockInitialValues({'memos': '{broken'});
    await MemoStorage.loadMemos();
    // 실패 때 빈 목록을 받은 화면이 아직 그 목록을 들고 있을 수 있다.
    await (await prefs()).setString('memos', Memo.encodeList([memo('a')]));
    expect((await MemoStorage.loadMemos()).single.id, 'a');
    expect(MemoStorage.readFailed.value, isTrue);
    expect(await MemoStorage.saveMemos([]), isFalse);
    expect(Memo.decodeList((await prefs()).getString('memos')!).single.id, 'a');
  });

  test('먼저 남긴 보관본은 덮지 않고 다른 내용은 따로 하나 더 둔다', () async {
    SharedPreferences.setMockInitialValues({
      'memos': '{second',
      MemoStorage.backupKey: '{first',
    });
    await MemoStorage.loadMemos();
    final p = await prefs();
    expect(p.getString(MemoStorage.backupKey), '{first');
    final extra = p
        .getKeys()
        .where((k) => k.startsWith('${MemoStorage.backupKey}.'))
        .toList();
    expect(extra, hasLength(1));
    expect(p.getString(extra.single), '{second');

    // 같은 내용으로 또 실패해도 보관본이 늘지 않는다.
    await MemoStorage.loadMemos();
    expect(
      p.getKeys().where((k) => k.startsWith(MemoStorage.backupKey)),
      hasLength(2),
    );
  });

  test('정상 저장값은 그대로 읽고 저장도 된다(실패 표시 없음)', () async {
    SharedPreferences.setMockInitialValues({
      'memos': Memo.encodeList([memo('a')]),
    });
    expect((await MemoStorage.loadMemos()).single.id, 'a');
    expect(MemoStorage.readFailed.value, isFalse);
    expect(await MemoStorage.saveMemos([memo('a'), memo('b')]), isTrue);
    expect((await MemoStorage.loadMemos()).map((m) => m.id), ['a', 'b']);
    expect((await prefs()).getString(MemoStorage.backupKey), isNull);
  });

  test('저장값이 없으면(처음 켠 사람) 실패가 아니다', () async {
    SharedPreferences.setMockInitialValues({});
    expect(await MemoStorage.loadMemos(), isEmpty);
    expect(MemoStorage.readFailed.value, isFalse);
    expect(await MemoStorage.saveMemos([memo('a')]), isTrue);
  });

  testWidgets('목록 화면은 읽기 실패를 한국어로 안내하고 저장값을 지킨다', (tester) async {
    SharedPreferences.setMockInitialValues({'memos': '{broken'});
    final strings = AppStrings.fromCode('ko');
    await tester.runAsync(() async {
      await tester.pumpWidget(const MaterialApp(home: MemoListScreen()));
      await tester.pumpAndSettle();
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();

    expect(find.text(strings.memoReadFailedTitle), findsOneWidget);
    expect(find.text(strings.memoReadFailedBody), findsOneWidget);
    await tester.tap(find.text(strings.memoReadFailedOk));
    await tester.pumpAndSettle();
    expect(find.text(strings.memoReadFailedTitle), findsNothing);

    final p = await tester.runAsync(prefs);
    expect(p!.getString('memos'), '{broken');
    expect(p.getString(MemoStorage.backupKey), '{broken');
  });
}
