import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simple_memo_app/models/memo.dart';
import 'package:simple_memo_app/services/export_import_service.dart';
import 'package:simple_memo_app/services/memo_storage.dart';
import 'package:simple_memo_app/services/snapshot_store.dart';

// T-261206-031 — 가져오기 결과의 첫 값은 백업 안 메모 수가 아니라
// 이번에 실제로 더하거나 바꾼 메모 수다. 바뀐 것이 0개면 화면이
// 「가져올 메모가 없습니다」로 가고 되돌리기 단추를 보이지 않는다.
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
  });

  Memo memo(String id, String content, DateTime updatedAt) => Memo(
    id: id,
    content: content,
    createdAt: DateTime(2026, 1, 1),
    updatedAt: updatedAt,
  );

  final day1 = DateTime(2026, 1, 1, 9);
  final day3 = DateTime(2026, 1, 3, 9);

  test('① 빈 저장소에 새 메모 3개 → (3, 3)', () async {
    final source = Memo.encodeList([
      memo('a', 'A', day1),
      memo('b', 'B', day1),
      memo('c', 'C', day1),
    ]);

    expect(await ExportImportService.importFromSource(source), (3, 3));
    expect(await SnapshotStore.hasSnapshot(), isTrue);
  });

  test('② 같은 것 1·더 새것 1·새 id 1 → 첫 값은 바뀐 2개, 전체 3', () async {
    await MemoStorage.saveMemos([
      memo('a', '기존 a', day1),
      memo('b', '기존 b', day1),
    ]);
    final source = Memo.encodeList([
      memo('a', '기존 a', day1), // 같은 id, 같은 updatedAt → 그대로
      memo('b', '새 b', day3), // 같은 id, 더 나중 updatedAt → 바뀜
      memo('c', '새 c', day1), // 새 id → 더함
    ]);

    expect(await ExportImportService.importFromSource(source), (2, 3));
    final saved = {for (final m in await MemoStorage.loadMemos()) m.id: m};
    expect(saved['a']!.content, '기존 a');
    expect(saved['b']!.content, '새 b');
    expect(saved['c']!.content, '새 c');
    expect(await SnapshotStore.hasSnapshot(), isTrue);
  });

  test('③ 이미 있는 메모만 든 백업 → (0, 2), 저장 안 함·되돌리기 기록 없음', () async {
    await MemoStorage.saveMemos([
      memo('a', '기존 a', day1),
      memo('b', '기존 b', day1),
    ]);
    // 예전 가져오기의 되돌리기 기록이 남아 있어도 이번 결과로 쓰이면 안 된다.
    await SnapshotStore.save(Memo.encodeList([memo('old', '옛 기록', day1)]));
    final source = Memo.encodeList([
      memo('a', '기존 a', day1),
      memo('b', '기존 b', day1),
    ]);
    var saveCalls = 0;

    final result = await ExportImportService.importBytes(
      utf8.encode(source),
      saveMemos: (memos) async {
        saveCalls++;
        return MemoStorage.saveMemos(memos);
      },
    );

    expect(result, (0, 2));
    expect(saveCalls, 0);
    expect(await SnapshotStore.hasSnapshot(), isFalse);
    final saved = await MemoStorage.loadMemos();
    expect(saved.map((m) => m.content), ['기존 a', '기존 b']);
  });

  test('백업 쪽이 더 오래된 메모만 → 첫 값 0 (합치기 규칙대로 바뀌지 않음)', () async {
    await MemoStorage.saveMemos([memo('a', '최신 a', day3)]);
    final source = Memo.encodeList([memo('a', '옛 a', day1)]);

    expect(await ExportImportService.importFromSource(source), (0, 1));
    expect((await MemoStorage.loadMemos()).single.content, '최신 a');
    expect(await SnapshotStore.hasSnapshot(), isFalse);
  });

  test('④ 빈 백업 → (0, 0)', () async {
    await MemoStorage.saveMemos([memo('a', '기존 a', day1)]);

    expect(await ExportImportService.importFromSource('[]'), (0, 0));
    expect(await SnapshotStore.hasSnapshot(), isFalse);
    expect((await MemoStorage.loadMemos()).single.content, '기존 a');
  });
}
