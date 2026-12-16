import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../features/memos/services/attachment_store.dart';
import '../features/memos/services/todo_memo_migration.dart';
import '../features/web/services/web_memo_store.dart';
import '../models/memo.dart';
import 'snapshot_store.dart';

class MemoStorage {
  static const _key = 'memos';

  /// 읽지 못한 원본 저장값을 따로 두는 곳 (T-261202-105). 같은 이름의 파일도
  /// 앱 문서 폴더에 남긴다(파일을 쓸 수 있을 때만).
  static const backupKey = 'memos.bak';
  static const backupFileName = 'memos.bak';

  /// 저장된 메모를 읽지 못했다 — 목록 화면이 듣고 사용자에게 안내한다.
  /// 한 번 켜지면 앱을 다시 켤 때까지 그대로다(그동안 저장도 막힌다).
  static final ValueNotifier<bool> readFailed = ValueNotifier<bool>(false);

  /// 웹에서만 쓴다. 폰 저장은 이 값을 바꾸지 않는다.
  static bool webHasLoaded = false;
  static bool webHoldLocal = false;
  static final ValueNotifier<bool> webAuthExpired = ValueNotifier<bool>(false);
  static final ValueNotifier<bool> webSaveFailed = ValueNotifier<bool>(false);
  static final ValueNotifier<int> webConflictTick = ValueNotifier<int>(0);
  static final ValueNotifier<int> webListEpoch = ValueNotifier<int>(0);
  static final ValueNotifier<int> webNoticeSeq = ValueNotifier<int>(0);
  static WebNoticeKind? webNoticeKind;
  static final ValueNotifier<WebMemoRewrite?> webRewrite =
      ValueNotifier<WebMemoRewrite?>(null);

  static WebMemoStore? _webStore;

  static WebMemoStore get _webMemos => _webStore ??= WebMemoStore(
    hooks: WebMemoHooks(
      readFailed: (value) => readFailed.value = value,
      authExpired: (value) => webAuthExpired.value = value,
      saveFailed: (value) => webSaveFailed.value = value,
      holdLocal: (value) => webHoldLocal = value,
      loaded: () => webHasLoaded = true,
      conflict: () => webConflictTick.value++,
      listChanged: () => webListEpoch.value++,
      rewrite: (rewrite) => webRewrite.value = rewrite,
      notice: (kind) {
        webNoticeKind = kind;
        webNoticeSeq.value++;
      },
    ),
  );

  /// 웹 화면이 그리는 목록. 서버 행과 아직 못 보낸 변경을 합친다. 폰에서는 빈 목록.
  static List<Memo> webVisibleMemos() {
    if (!kIsWeb) return const [];
    return List<Memo>.of(_webMemos.visible);
  }

  /// 웹 편집을 열 때. 화면이 연 [memo] 의 기준 `updatedAt` 을 고정하고 그 표만 돌려준다.
  /// 폰에서는 0 을 돌려주고 아무것도 하지 않는다.
  static int beginWebEdit(Memo memo) {
    if (!kIsWeb) return 0;
    return _webMemos.beginEdit(memo);
  }

  /// 웹 목록 저장. 최신 목록에 [changed] 만 얹는다. 폰에서는 그 목록만 저장한다.
  static Future<bool> saveWebChanges({
    required List<Memo> changed,
    List<String> removed = const [],
    List<String>? order,
    bool flagsOnly = false,
  }) {
    if (!kIsWeb) return saveMemos(changed);
    return _webMemos.saveChanges(
      changed: changed,
      removed: removed,
      order: order,
      flagsOnly: flagsOnly,
    );
  }

  /// 웹 편집을 닫고 마지막 저장이 끝난 뒤. 이 [token] 의 기준만 푼다. 폰에서는 아무것도 하지 않는다.
  static void endWebEdit(int token) {
    if (!kIsWeb || token == 0) return;
    _webMemos.endEdit(token);
  }

  // 읽기에 실패한 prefs 인스턴스. 앱에서는 프로세스당 하나뿐이라 「앱을 다시 켤 때까지」
  // 저장을 막는다. 시험은 setMockInitialValues 로 새 인스턴스를 받으므로 시험끼리 번지지 않는다.
  // 한 번 실패한 뒤 다시 읽기에 성공해도 풀지 않는다 — 실패 때 빈 목록을 받은 화면이
  // 아직 그 빈 목록을 들고 있을 수 있어서다.
  static SharedPreferences? _failedIn;
  static bool _failedWithoutPrefs = false;

  static bool _isBlocked(SharedPreferences? prefs) =>
      _failedWithoutPrefs || (prefs != null && identical(prefs, _failedIn));

  static Future<List<Memo>> loadMemos({bool throwOnError = false}) async {
    if (kIsWeb) return _webMemos.loadMemos(throwOnError: throwOnError);
    // 옛 할 일 탭의 할 일을 처음 한 번 메모로 옮긴다 (T-261113-024). 모든 화면이
    // 이 길로 메모를 읽으므로 여기서 하면 어느 화면이 먼저 열려도 빠짐이 없다.
    try {
      await TodoMemoMigration.ensureMigrated(memosKey: _key);
    } catch (e) {
      debugPrint('[MemoStorage.loadMemos] todo migration: $e');
    }
    SharedPreferences? prefs;
    try {
      prefs = await SharedPreferences.getInstance();
      if (!_isBlocked(prefs)) readFailed.value = false;
      final data = prefs.getString(_key);
      if (data == null || data.isEmpty) return [];
      return _decodeStrict(data);
    } catch (e) {
      // 예전에는 여기서 조용히 빈 목록을 돌려줬다. 그 빈 목록에 메모 하나를 더해
      // 저장하면 기존 메모 전부가 [새 메모 1개]로 덮였다 (T-261202-105).
      // 이제는 실패를 기록해 저장을 막고, 원본을 따로 보관한다.
      debugPrint('[MemoStorage.loadMemos] read failed: $e');
      await _recordReadFailure(prefs);
      if (throwOnError) rethrow;
      return [];
    }
  }

  // 목록이 아니거나 줄 하나라도 메모 모양이 아니면 실패로 본다 —
  // 조용히 건너뛰면 그 줄이 다음 저장 때 사라진다.
  static List<Memo> _decodeStrict(String data) {
    final decoded = jsonDecode(data);
    if (decoded is! List) {
      throw const FormatException('Could not read existing memos');
    }
    return [
      for (final row in decoded)
        if (row is Map<String, dynamic>)
          Memo.fromJson(row)
        else
          throw const FormatException('Could not read existing memos'),
    ];
  }

  static Future<void> _recordReadFailure(SharedPreferences? prefs) async {
    if (prefs == null) {
      _failedWithoutPrefs = true;
    } else {
      _failedIn = prefs;
    }
    readFailed.value = true;
    if (prefs == null) return;
    final Object? raw;
    try {
      raw = prefs.get(_key);
    } catch (e) {
      debugPrint('[MemoStorage] backup read: $e');
      return;
    }
    if (raw == null) return;
    final text = raw is String ? raw : raw.toString();
    try {
      // 먼저 남긴 보관본은 덮지 않는다. 내용이 다르면 시각을 붙인 이름으로 하나 더 둔다.
      final existing = prefs.getString(backupKey);
      // 같은 내용이 이미 어느 보관본(기본·시각 붙은 것)에든 있으면 또 만들지 않는다.
      final alreadyKept = prefs
          .getKeys()
          .where((k) => k == backupKey || k.startsWith('$backupKey.'))
          .any((k) => prefs.getString(k) == text);
      if (existing == null) {
        await prefs.setString(backupKey, text);
      } else if (!alreadyKept) {
        await prefs.setString(
          '$backupKey.${DateTime.now().millisecondsSinceEpoch}',
          text,
        );
      }
    } catch (e) {
      debugPrint('[MemoStorage] backup prefs: $e');
    }
    // 파일 보관본은 기다리지 않는다 — 읽기 결과(빈 목록·실패 표시)가 파일 쓰기에 묶이지 않게.
    unawaited(_writeBackupFile(text));
  }

  static Future<void> _writeBackupFile(String text) async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      var file = File('${dir.path}/$backupFileName');
      if (await file.exists()) {
        if (await file.readAsString() == text) return;
        file = File(
          '${dir.path}/memos.${DateTime.now().millisecondsSinceEpoch}.bak',
        );
      }
      await file.writeAsString(text, flush: true);
    } catch (e) {
      // 시험 환경 등 파일을 못 쓰는 곳 — prefs 보관본은 이미 남겼다.
      debugPrint('[MemoStorage] backup file: $e');
    }
  }

  static Future<bool> saveMemos(List<Memo> memos) async {
    if (kIsWeb) return _webMemos.saveMemos(memos);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_isBlocked(prefs)) {
        // 읽지 못한 메모를 지금 들고 있는 목록으로 덮지 않는다 (T-261202-105).
        debugPrint('[MemoStorage.saveMemos] blocked: stored memos unreadable');
        return false;
      }
      return await prefs.setString(_key, Memo.encodeList(memos));
    } catch (e) {
      // 저장 실패 시 크래시 방지 — 다음 저장 시 재시도됨
      debugPrint('[MemoStorage.saveMemos] $e');
      return false;
    }
  }

  /// 즉시 영구삭제 (휴지통 항목 개별). 활성 메모(deletedAt == null)는 무변경.
  /// 제거된 메모 수 반환.
  static Future<int> deleteForever(Set<String> ids) {
    if (kIsWeb) {
      return _webPurge((m) => ids.contains(m.id) && m.deletedAt != null);
    }
    return _removeWhere((m) => ids.contains(m.id) && m.deletedAt != null);
  }

  /// 휴지통 비우기. 활성 메모(deletedAt == null)는 무변경. 제거된 메모 수 반환.
  static Future<int> emptyTrash() {
    if (kIsWeb) return _webPurge((m) => m.deletedAt != null);
    return _removeWhere((m) => m.deletedAt != null);
  }

  /// 웹 영구삭제. 지금 보이는 목록에서 빼고, 읽기를 먼저 하지 않는다.
  static Future<int> _webPurge(bool Function(Memo) shouldRemove) async {
    final all = _webMemos.visible;
    final removed = all.where(shouldRemove).toList();
    if (removed.isEmpty) return 0;
    final survivors = [
      for (final memo in all)
        if (!shouldRemove(memo)) memo,
    ];
    if (!await _webMemos.saveMemos(survivors)) return 0;
    return removed.length;
  }

  /// 영구삭제 단일 펀넬 — 메모 제거 + 그 메모들의 첨부 파일 삭제 (T-260829-022).
  /// 파일 삭제는 메모 저장이 성공한 뒤에만 — [saveMemos] 가 실패하면(디스크 오류 등)
  /// 메모는 여전히 prefs 에 남아있으므로 파일을 건드리지 않고 0 을 반환한다.
  /// 살아남는 메모가 여전히 참조하는 파일도 지우지 않으며, 스토어가 없으면
  /// (테스트·초기화 실패) 파일 삭제 단계를 건너뛴다.
  static Future<int> _removeWhere(bool Function(Memo) shouldRemove) async {
    final all = await loadMemos();
    final removed = <Memo>[];
    final survivors = <Memo>[];
    for (final m in all) {
      (shouldRemove(m) ? removed : survivors).add(m);
    }
    if (removed.isEmpty) return 0;
    if (!await saveMemos(survivors)) return 0; // 저장 실패 — 파일은 건드리지 않는다 (메모가 아직 참조 중)
    final store = AttachmentStore.maybeInstance;
    if (store != null) {
      final stillReferenced = survivors.expand((m) => m.imageFiles).toSet();
      try {
        stillReferenced.addAll(await SnapshotStore.referencedImages());
      } catch (_) {
        // If undo metadata cannot be read, keep files until references are known.
        return removed.length;
      }
      final orphaned = removed
          .expand((m) => m.imageFiles)
          .where((name) => !stillReferenced.contains(name));
      await store.delete(orphaned);
    }
    return removed.length;
  }
}
