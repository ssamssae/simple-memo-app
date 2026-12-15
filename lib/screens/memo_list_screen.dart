import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../features/memos/services/attachment_store.dart';
import '../features/memos/services/checklist_text.dart';
import '../features/memos/services/favorite_order.dart';
import '../features/memos/services/memo_done_ops.dart';
import '../features/memos/widgets/attachment_thumbnail.dart';
import '../features/memos/widgets/collapse_out.dart';
import '../features/memos/widgets/memo_done_checkbox.dart';
import '../l10n/app_strings.dart';
import '../models/memo.dart';
import '../services/app_review_service.dart';
import '../services/memo_storage.dart';
import '../services/snapshot_store.dart';
import '../services/settings_service.dart';
import '../utils/app_palette.dart';
import 'memo_edit_screen.dart';
import 'search_screen.dart';

class MemoListScreen extends StatefulWidget {
  const MemoListScreen({
    super.key,
    this.requestReviewPrompt,
    this.doneDelay = const Duration(seconds: 1),
    this.onDoneChanged,
  });

  final Future<AppReviewPromptResult> Function()? requestReviewPrompt;

  /// 체크 칸을 누른 뒤 줄이 접혀 완료 탭으로 가기까지 기다리는 시간 (T-261113-024).
  final Duration doneDelay;

  /// 메모를 완료로 저장한 뒤 부른다. HomeShell 이 완료 탭을 다시 읽게 한다.
  final VoidCallback? onDoneChanged;

  @override
  State<MemoListScreen> createState() => MemoListScreenState();
}

class MemoListScreenState extends State<MemoListScreen>
    with WidgetsBindingObserver {
  // 고아 첨부 파일 정리는 프로세스당 1회(cold start)만 — resume 때 돌리면
  // 열려 있는 편집 세션의 대기 파일(아직 어느 메모도 참조 안 함)을 지운다.
  static bool _orphanSweepDone = false;

  @visibleForTesting
  static void resetOrphanSweepForTest() => _orphanSweepDone = false;

  @visibleForTesting
  static void markOrphanSweepDoneForTest() => _orphanSweepDone = true;

  // [요구사항 1] 단일 리스트로만 관리. 즐겨찾기가 앞, 일반이 뒤 순서 유지.
  List<Memo> _memos = [];
  bool _isLoading = true;
  final ScrollController _listScrollController = ScrollController();
  final ValueNotifier<int> _closeSwipeNotifier = ValueNotifier(0);
  AppReviewService? _reviewService;
  final Set<String> _openSwipeIds = {};
  bool _buttonTapped = false;
  Offset? _pointerDownPos;
  static const _tapTolerance = 15.0;

  bool _isEditMode = false;
  final Set<String> _selectedIds = {};

  // 체크 칸 (T-261113-024). 누르면 1초 동안 그 자리에서 체크·취소선으로 보이고(_doneTimers),
  // 그 뒤 접히며(_leavingIds) 다 접히면 doneAt 을 저장한다. 1초 안에 다시 누르면 취소.
  final Map<String, Timer> _doneTimers = {};
  final Set<String> _leavingIds = {};

  // 웹에서 읽기를 보낸 뒤 이 화면이 메모를 고치면, 그 읽기 답으로 _memos 를 갈지 않는다.
  int _webSaves = 0;
  bool _reconcileWanted = false;
  bool _reconciling = false;

  // 이동(드래그) 중 휠 스크롤 지원용 활성 드래그 포인터 추적.
  // 드래그를 시작한 마우스 포인터의 id·최근 위치를 기억해 뒀다가,
  // 휠로 리스트를 움직인 직후 같은 위치로 delta-0 move 를 주입해
  // SliverReorderableList 가 insert 인덱스를 재계산하게 만든다 (아래 주석 참조).
  int? _dragPointerId;
  Offset? _dragPointerPosition;
  int _dragPointerButtons = kPrimaryButton;
  bool _reorderDragActive = false;

  void _onPointerDownForDragTracking(PointerDownEvent event) {
    if (event.kind != PointerDeviceKind.mouse) return;
    _dragPointerId = event.pointer;
    _dragPointerPosition = event.position;
    _dragPointerButtons = event.buttons;
  }

  void _onPointerMoveForDragTracking(PointerMoveEvent event) {
    if (event.pointer != _dragPointerId) return;
    _dragPointerPosition = event.position;
  }

  void _onPointerEndForDragTracking(PointerEvent event) {
    if (event.pointer != _dragPointerId) return;
    _dragPointerId = null;
    _dragPointerPosition = null;
  }

  void _toggleEditMode() {
    setState(() {
      _isEditMode = !_isEditMode;
      if (!_isEditMode) _selectedIds.clear();
    });
    _closeAllSwipes();
  }

  void _toggleSelected(String id) {
    setState(() {
      if (!_selectedIds.add(id)) _selectedIds.remove(id);
    });
  }

  Future<void> _deleteSelected() async {
    if (_selectedIds.isEmpty) return;
    final count = _selectedIds.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppStrings.of(context).deleteMemoTitle),
        content: Text(AppStrings.of(context).deleteSelectedConfirm(count)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(AppStrings.of(context).cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFFE5534B),
            ),
            child: Text(AppStrings.of(context).delete),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      // hard-delete 대신 soft-delete: 선택된 활성 메모에 deletedAt 마킹(휴지통行).
      // 제자리 마킹이라 UNDO 시 deletedAt 만 지우면 원위치 복귀.
      final now = DateTime.now();
      final deletedIds = _memos
          .where((m) => m.deletedAt == null && _selectedIds.contains(m.id))
          .map((m) => m.id)
          .toList();
      setState(() {
        for (int i = 0; i < _memos.length; i++) {
          if (deletedIds.contains(_memos[i].id)) {
            _memos[i] = _memos[i].copyWith(deletedAt: now);
          }
        }
        _selectedIds.clear();
        _isEditMode = false;
      });
      MemoStorage.noteWebWrite();
      await _saveMemos(
        changed: [
          for (final memo in _memos)
            if (deletedIds.contains(memo.id)) memo,
        ],
      );
      if (!mounted) return;
      _showDeleteUndoSnackBar(deletedIds);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadMemos();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    for (final timer in _doneTimers.values) {
      timer.cancel();
    }
    _listScrollController.dispose();
    _closeSwipeNotifier.dispose();
    super.dispose();
  }

  // 이동(reorder) 드래그 중에는 드래그 프록시가 휠 이벤트를 가로채
  // 리스트 Scrollable 의 기본 휠 처리가 못 받는다 (아니키 재보고 2026-07-11,
  // 편집 화면 PR#76 과 동일 패턴). 프록시에서 받은 휠을 리스트 스크롤로 넘긴다.
  void _handleListPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || !_listScrollController.hasClients) {
      return;
    }
    final position = _listScrollController.position;
    final target = (position.pixels + event.scrollDelta.dy)
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble();
    if (target == position.pixels) return;
    position.jumpTo(target);
    _syncReorderDragAfterScroll();
  }

  // SliverReorderableList 는 포인터 move·자체 edge auto-scroll 때만 insert
  // 인덱스를 재계산한다. 외부 jumpTo 뒤 포인터가 안 움직인 채 드롭되면
  // stale 인덱스의 아이템이 이미 뷰포트 밖에서 dispose 돼
  // _itemOffsetAt 의 null 크래시가 난다 (Flutter 3.41 reorderable_list.dart:1027).
  // 드래그 포인터 위치 그대로 delta-0 move 를 주입해 재계산 경로를 태운다 —
  // 커서 아래 드롭 슬롯(gap)도 휠 직후 바로 갱신되는 효과.
  void _syncReorderDragAfterScroll() {
    if (!_reorderDragActive) return;
    final pointer = _dragPointerId;
    final position = _dragPointerPosition;
    if (pointer == null || position == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_reorderDragActive || _dragPointerId != pointer) return;
      GestureBinding.instance.handlePointerEvent(
        PointerMoveEvent(
          pointer: pointer,
          position: position,
          kind: PointerDeviceKind.mouse,
          buttons: _dragPointerButtons,
        ),
      );
    });
  }

  Widget _dragProxyDecorator(Widget child, int index, Animation<double> a) {
    return Listener(
      onPointerSignal: _handleListPointerSignal,
      onPointerMove: _onPointerMoveForDragTracking,
      // elevation 2 는 이동 모드 판정 신호(테스트가 찾음). 둥근 카드가 그대로
      // 떠 보이도록 바탕은 투명·그림자는 둥글게 (T-261028-009).
      child: Material(
        elevation: 2,
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: child,
      ),
    );
  }

  // 앱이 다시 활성화될 때 저장소를 다시 읽는다. 시간 경과 자동 영구삭제는 하지 않는다.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _loadMemos();
    }
  }

  // [요구사항 8] 즐겨찾기=항상 위, 일반=아래. .where()는 원래 순서 유지(stable).
  void _ensureGroupOrder() {
    final favs = _memos.where((m) => m.isFavorite).toList();
    final normals = _memos.where((m) => !m.isFavorite).toList();
    _memos = [...favs, ...normals];
  }

  bool _webReadStale(int seen) =>
      kIsWeb && seen != MemoStorage.webWriteGeneration;

  void _armReconcile() {
    if (!kIsWeb) return;
    _reconcileWanted = true;
    if (_webSaves > 0 || _reconciling) return;
    unawaited(_reconcileWeb());
  }

  /// 저장이 끝난 뒤 한 번 더 읽어 맞춘다. 그 사이에 다시 고쳤으면 그 답은 쓰지 않는다.
  Future<void> _reconcileWeb() async {
    if (_reconciling || _webSaves > 0) return;
    _reconciling = true;
    _reconcileWanted = false;
    var again = false;
    try {
      final seen = MemoStorage.webWriteGeneration;
      final fresh = await MemoStorage.loadMemos();
      if (!mounted) return;
      if (_webReadStale(seen) || _webSaves > 0) {
        again = true;
        return;
      }
      if (MemoStorage.webHoldLocal) return;
      setState(() {
        _memos = fresh;
        _ensureGroupOrder();
        _isLoading = false;
      });
    } finally {
      _reconciling = false;
      if (again && mounted) _armReconcile();
    }
  }

  Future<void> _loadMemos() async {
    final seen = MemoStorage.webWriteGeneration;
    try {
      final memos = await MemoStorage.loadMemos();
      // 고아 정리는 프로세스당 1회만 시도한다 — 플래그는 이 첫 패스에서 항상 세팅해
      // 이후 resume 으로 미뤄지지 않게 하고, 그 안에서만 참조 목록이 비어 있으면
      // 건너뛴다. loadMemos 는 읽기 실패 때도 빈 목록을 돌려주므로(실패는
      // MemoStorage.readFailed 로 따로 알린다, T-261202-105) 빈 목록 = 「메모 0개」와
      // 구분이 안 되고, 그 상태에서 돌리면 1일 넘은 첨부 전부가 지워진다 (Task 3 리뷰 지적).
      final store = AttachmentStore.maybeInstance;
      if (!kIsWeb && store != null && !_orphanSweepDone) {
        _orphanSweepDone = true;
        if (memos.isNotEmpty) {
          try {
            final referenced = memos.expand((m) => m.imageFiles).toSet()
              ..addAll(await SnapshotStore.referencedImages());
            unawaited(store.sweepOrphans(referenced));
          } catch (_) {
            // Keep photos when undo metadata is unreadable; still display memos.
          }
        }
      }
      if (!mounted) return;
      if (_webReadStale(seen)) {
        _armReconcile();
        setState(() => _isLoading = false);
        _showLoadNotices();
        return;
      }
      final holdLocal =
          kIsWeb && MemoStorage.webHoldLocal && _memos.isNotEmpty;
      if (!holdLocal) {
        setState(() {
          _memos = memos;
          _ensureGroupOrder();
          _isLoading = false;
        });
      } else {
        setState(() => _isLoading = false);
      }
      _showLoadNotices();
    } catch (e) {
      debugPrint('[_loadMemos] $e');
      if (!mounted) return;
      setState(() {
        _memos = [];
        _isLoading = false;
      });
    }
  }

  void _selectAll() {
    setState(() {
      _selectedIds
        ..clear()
        // 보이는 메모만 선택 — 휴지통·완료 메모는 리스트에 안 보이므로 제외.
        ..addAll(_memos.where(MemoDoneOps.isOpen).map((m) => m.id));
    });
  }

  /// 폰은 목록 전체를 저장한다. 웹은 [changed]·[removed] 만 최신 목록 위에 얹는다.
  /// [order] 는 즐겨찾기·순서·새 메모처럼 줄 순서가 바뀐 때만 넘긴다.
  Future<void> _saveMemos({
    List<Memo>? changed,
    List<String> removed = const [],
    List<String>? order,
  }) async {
    if (kIsWeb) _webSaves++;
    try {
      await _saveMemosBody(changed: changed, removed: removed, order: order);
    } finally {
      if (kIsWeb) {
        _webSaves--;
        if (_reconcileWanted && _webSaves == 0) _armReconcile();
      }
    }
  }

  Future<void> _saveMemosBody({
    List<Memo>? changed,
    List<String> removed = const [],
    List<String>? order,
  }) async {
    final conflictsBefore = MemoStorage.webConflictTick.value;
    final epochBefore = MemoStorage.webListEpoch.value;
    final bool saved;
    if (kIsWeb) {
      saved = await MemoStorage.saveWebChanges(
        changed: changed ?? const <Memo>[],
        removed: removed,
        order: order,
      );
    } else {
      saved = await MemoStorage.saveMemos(_memos);
    }
    if (!mounted) return;
    if (kIsWeb && MemoStorage.webListEpoch.value != epochBefore) {
      final seen = MemoStorage.webWriteGeneration;
      final fresh = await MemoStorage.loadMemos();
      if (!mounted) return;
      if (_webReadStale(seen)) {
        _armReconcile();
      } else if (!MemoStorage.webHoldLocal) {
        setState(() {
          _memos = fresh;
          _ensureGroupOrder();
        });
      }
    }
    if (kIsWeb && MemoStorage.webAuthExpired.value) {
      _showWebSnack(AppStrings.of(context).webLoginExpiredBody);
      return;
    }
    // 저장값을 읽지 못해 저장이 막혔다 — 저장된 줄 알지 않게 알린다 (T-261202-105).
    if (!saved && MemoStorage.readFailed.value) {
      _showWebSnack(AppStrings.of(context).memoReadFailedSaveBlocked);
      return;
    }
    if (kIsWeb && !saved) {
      _showWebSnack(AppStrings.of(context).webSaveFailed);
      return;
    }
    if (kIsWeb && MemoStorage.webConflictTick.value != conflictsBefore) {
      _showWebSnack(AppStrings.of(context).webConflictKept);
    }
  }

  void _showWebSnack(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(SnackBar(content: Text(message)));
  }

  // 저장된 메모를 읽지 못했을 때 한 번 안내한다. 저장은 MemoStorage 가 막는다.
  bool _readFailedNoticeShown = false;

  void _showLoadNotices() {
    if (kIsWeb && MemoStorage.webAuthExpired.value) {
      _showAuthNotice();
      return;
    }
    if (MemoStorage.readFailed.value) _showReadFailedNotice();
  }

  bool _authNoticeShown = false;

  void _showAuthNotice() {
    if (_authNoticeShown || !mounted) return;
    _authNoticeShown = true;
    final strings = AppStrings.of(context);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(strings.webLoginExpiredTitle),
        content: Text(strings.webLoginExpiredBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(strings.memoReadFailedOk),
          ),
        ],
      ),
    );
  }

  void _showReadFailedNotice() {
    if (_readFailedNoticeShown || !mounted) return;
    _readFailedNoticeShown = true;
    final strings = AppStrings.of(context);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(strings.memoReadFailedTitle),
        content: Text(strings.memoReadFailedBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(strings.memoReadFailedOk),
          ),
        ],
      ),
    );
  }

  Future<void> _maybeRequestReviewAfterMemoSaved() async {
    if (kIsWeb) return;
    final shouldRequest = await SettingsService.instance
        .recordMemoSavedForReviewPrompt();
    if (!shouldRequest || !mounted) return;
    await (widget.requestReviewPrompt ??
        (_reviewService ??= AppReviewService()).requestInAppReview)();
  }

  // soft-delete 복구(UNDO): 해당 id 들의 deletedAt 만 지운다. 제자리 마킹이라
  // _memos 순서가 보존돼 원위치(즐겨찾기/일반 그룹 내 위치)로 그대로 복귀한다.
  Future<void> _restoreFromTrash(List<String> ids) async {
    if (ids.isEmpty || !mounted) return;
    // 알림은 다른 탭·화면 위에서도 눌린다. 그사이 바뀐 저장소를 예전 목록으로
    // 덮어쓰지 않도록 최신 목록을 읽은 뒤 고친다.
    await _loadMemos();
    if (!mounted) return;
    setState(() {
      for (int i = 0; i < _memos.length; i++) {
        if (_memos[i].deletedAt != null && ids.contains(_memos[i].id)) {
          _memos[i] = _memos[i].copyWith(deletedAt: null);
        }
      }
    });
    MemoStorage.noteWebWrite();
    await _saveMemos(
      changed: [
        for (final memo in _memos)
          if (ids.contains(memo.id)) memo,
      ],
    );
  }

  void _showDeleteUndoSnackBar(List<String> deletedIds) {
    if (deletedIds.isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          deletedIds.length == 1
              ? AppStrings.of(context).memoDeleted
              : AppStrings.of(context).memosDeleted(deletedIds.length),
        ),
        // Action snackbars persist by default. Keep undo reachable for screen
        // readers; otherwise close it so later notices are not queued behind it.
        persist: MediaQuery.accessibleNavigationOf(context),
        duration: const Duration(seconds: 5),
        showCloseIcon: true,
        action: SnackBarAction(
          label: AppStrings.of(context).undoSpaced,
          onPressed: () async {
            await _restoreFromTrash(deletedIds);
          },
        ),
      ),
    );
  }

  void _closeAllSwipes() {
    _closeSwipeNotifier.value++;
    _openSwipeIds.clear();
  }

  void _onSwipeOpened(String id) {
    _openSwipeIds.add(id);
  }

  void _onSwipeClosed(String id) {
    _openSwipeIds.remove(id);
  }

  bool _hasOtherOpen(String id) {
    return _openSwipeIds.any((x) => x != id);
  }

  void _onButtonTapped() {
    _buttonTapped = true;
  }

  // --- 바텀바(HomeShell)에서 호출하는 public 진입점 ---

  /// 바텀바 '새메모' 탭 → 새 메모 편집기 열기.
  Future<void> startNewMemo() => _addMemo();

  /// 바텀바 '메모' 탭 복귀·설정 탭의 새메모 전 재로드 (설정 탭에서 복원·가져오기로 변경됐을 수 있음).
  Future<void> reloadMemos() => _loadMemos();

  // --- 메모 CRUD (모두 id 기반) ---

  Future<void> _openSearch() async {
    _closeAllSwipes();
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => const SearchScreen()),
    );
    if (!mounted) return;
    await reloadMemos();
  }

  Future<void> _addMemo() async {
    _closeAllSwipes();
    // 평가 요청은 편집 화면을 닫은 뒤에 한다(T-261206-028) — 첫 자동 저장 때 요청하면
    // 손님이 글을 쓰는 도중에 평가 창이 뜬다. 이번 편집에서 끼운 새 메모와 마지막 저장을 기억해 둔다.
    String? insertedId;
    String? webEditId;
    Future<void>? lastSave;
    try {
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => MemoEditScreen(
            // 편집 화면은 쓰는 도중에도 자동 저장한다(T-261202-105) — 같은 새 메모가 여러 번
            // 올 수 있으니 처음 한 번만 끼워 넣고, 그다음부터는 그 자리를 고친다.
            onSave: (newMemo) {
              if (!mounted) return;
              if (kIsWeb) {
                MemoStorage.noteWebWrite();
                if (webEditId == null) {
                  MemoStorage.beginWebEdit(newMemo);
                  webEditId = newMemo.id;
                }
              }
              final existing = _memos.indexWhere((m) => m.id == newMemo.id);
              if (existing != -1) {
                setState(() => _memos[existing] = newMemo);
              } else {
                setState(() {
                  final firstNormalIndex = _memos.indexWhere(
                    (m) => !m.isFavorite,
                  );
                  if (firstNormalIndex == -1) {
                    _memos.add(newMemo);
                  } else {
                    _memos.insert(firstNormalIndex, newMemo);
                  }
                });
                insertedId = newMemo.id;
              }
              final order = [for (final memo in _memos) memo.id];
              if (kIsWeb) {
                lastSave = (lastSave ?? Future<void>.value()).then(
                  (_) => _saveMemos(changed: [newMemo], order: order),
                  onError: (Object _, StackTrace _) =>
                      _saveMemos(changed: [newMemo], order: order),
                );
              } else {
                lastSave = _saveMemos();
              }
            },
            // 자동 저장된 새 메모를 다 지우고 나가면 그 메모를 거둔다.
            onDiscardNew: (memoId) {
              if (!mounted) return;
              if (kIsWeb) MemoStorage.noteWebWrite();
              setState(() => _memos.removeWhere((m) => m.id == memoId));
              if (memoId == insertedId) insertedId = null;
              if (kIsWeb) {
                lastSave = (lastSave ?? Future<void>.value()).then(
                  (_) => _saveMemos(removed: [memoId]),
                  onError: (Object _, StackTrace _) =>
                      _saveMemos(removed: [memoId]),
                );
              } else {
                lastSave = _saveMemos();
              }
            },
          ),
        ),
      );
      // 편집 화면이 닫혔다. 새 메모가 남았을 때만 저장이 끝난 뒤 한 번 센다(새 메모 하나 = 한 번).
      final keptId = insertedId;
      await lastSave;
      if (keptId == null || !mounted || !_memos.any((m) => m.id == keptId)) {
        return;
      }
      await _maybeRequestReviewAfterMemoSaved();
    } finally {
      final editId = webEditId;
      if (editId != null) MemoStorage.endWebEdit(editId);
    }
  }

  Future<void> _editMemo(String memoId) async {
    _closeAllSwipes();
    final index = _memos.indexWhere((m) => m.id == memoId);
    if (index == -1) return;

    final openedMemo = _memos[index];
    MemoStorage.beginWebEdit(openedMemo);
    Future<void>? lastSave;
    try {
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => MemoEditScreen(
            memo: openedMemo,
            onSave: (updatedMemo) {
              if (!mounted) return;
              final byUpdated = _memos.indexWhere((m) => m.id == updatedMemo.id);
              final opened = byUpdated == -1
                  ? _memos.indexWhere((m) => m.id == memoId)
                  : -1;
              // 둘 다 없으면 예전처럼 저장하지 않는다. 없는 자리를 목록 저장으로 덮지 않게.
              if (byUpdated == -1 && opened == -1) return;
              if (kIsWeb) MemoStorage.noteWebWrite();
              setState(() {
                _memos[byUpdated != -1 ? byUpdated : opened] = updatedMemo;
              });
              if (kIsWeb) {
                lastSave = (lastSave ?? Future<void>.value()).then(
                  (_) => _saveMemos(changed: [updatedMemo]),
                  onError: (Object _, StackTrace _) =>
                      _saveMemos(changed: [updatedMemo]),
                );
              } else {
                _saveMemos();
              }
            },
          ),
        ),
      );
      await lastSave;
    } finally {
      MemoStorage.endWebEdit(memoId);
    }
  }

  Future<void> _deleteMemo(String memoId) async {
    final index = _memos.indexWhere((m) => m.id == memoId);
    if (index == -1) return;
    final memo = _memos[index];

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(AppStrings.of(context).deleteMemoTitle),
        content: Text(AppStrings.of(context).deleteMemoConfirm(memo.firstLine)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(AppStrings.of(context).cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFFE5534B),
            ),
            child: Text(AppStrings.of(context).delete),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      setState(() {
        // hard-delete 대신 soft-delete: deletedAt 마킹(휴지통行). async 갭 후라 재조회.
        final i = _memos.indexWhere((m) => m.id == memoId);
        if (i != -1) {
          _memos[i] = _memos[i].copyWith(deletedAt: DateTime.now());
        }
      });
      MemoStorage.noteWebWrite();
      final i = _memos.indexWhere((memo) => memo.id == memoId);
      await _saveMemos(changed: i == -1 ? const [] : [_memos[i]]);
      if (!mounted) return;
      _showDeleteUndoSnackBar([memoId]);
    }
  }

  // 즐겨찾기 토글. 해제하면 즐겨찾기 전 일반 목록 자리로 돌아간다 (T-261101-034).
  // 예전 해제 분기는 적어 둔 자리(메모리에만 있던 앵커)를 버리고 일반 묶음 맨 위에 넣었다.
  // 자리는 이제 메모에 저장된다 — 규칙은 FavoriteOrder.
  void _toggleFavorite(String memoId) {
    if (_memos.every((m) => m.id != memoId)) return;
    MemoStorage.noteWebWrite();
    setState(() {
      _memos = FavoriteOrder.toggle(_memos, memoId);
    });
    _saveMemos(
      changed: [for (final memo in _memos) if (memo.id == memoId) memo],
      order: [for (final memo in _memos) memo.id],
    );
  }

  // --- 체크 칸 (T-261113-024) ---

  bool _isChecked(String id) =>
      _doneTimers.containsKey(id) || _leavingIds.contains(id);

  // 기다리거나 접히는 동안은 끌어 옮기기를 막는다 — 드래그 도중 목록 길이가 바뀌지 않게.
  bool get _reorderLocked => _doneTimers.isNotEmpty || _leavingIds.isNotEmpty;

  void _toggleDone(String memoId) {
    if (_leavingIds.contains(memoId)) return; // 이미 접히는 중
    final pending = _doneTimers.remove(memoId);
    if (pending != null) {
      // 1초 안에 다시 누름 — 체크 취소, 목록에 그대로 남는다.
      pending.cancel();
      HapticFeedback.selectionClick();
      setState(() {});
      return;
    }
    HapticFeedback.lightImpact();
    setState(() {
      _doneTimers[memoId] = Timer(widget.doneDelay, () {
        if (!mounted || _doneTimers.remove(memoId) == null) return;
        setState(() => _leavingIds.add(memoId));
      });
    });
  }

  // 줄이 다 접힌 뒤: 완료 시각을 저장한다. 다른 탭이 그사이 저장했을 수 있어
  // 저장값을 다시 읽고 이 메모 하나만 고친다. 배열 순서는 그대로 → 체크를 풀면 제자리.
  Future<void> _commitDone(String memoId) async {
    List<Memo> base;
    try {
      base = await MemoStorage.loadMemos(throwOnError: true);
    } catch (e) {
      debugPrint('[_commitDone] $e');
      if (mounted) setState(() => _leavingIds.remove(memoId));
      return;
    }
    if (!mounted) return;
    setState(() {
      _leavingIds.remove(memoId);
      _memos = MemoDoneOps.setDone(base, memoId, DateTime.now());
      _ensureGroupOrder();
    });
    MemoStorage.noteWebWrite();
    await _saveMemos(
      changed: [for (final memo in _memos) if (memo.id == memoId) memo],
    );
    widget.onDoneChanged?.call();
  }

  // [요구사항 7] 각 그룹 내부에서만 reorder.
  // _memos에서 해당 그룹의 원본 인덱스를 찾아 직접 조작.
  void _onReorderFav(int oldIndex, int newIndex) {
    _closeAllSwipes();

    // _memos 내 보이는(휴지통·완료 제외) 즐겨찾기 항목들의 원본 인덱스 목록.
    // 화면에 표시되는 리스트가 MemoDoneOps.isOpen 만이라 인덱스 정합을 맞춘다.
    final favOriginalIndices = <int>[];
    for (int i = 0; i < _memos.length; i++) {
      if (_memos[i].isFavorite && MemoDoneOps.isOpen(_memos[i])) {
        favOriginalIndices.add(i);
      }
    }

    if (oldIndex < 0 ||
        oldIndex >= favOriginalIndices.length ||
        newIndex < 0 ||
        newIndex >= favOriginalIndices.length) {
      return;
    }

    final movedMemo = _memos[favOriginalIndices[oldIndex]];
    setState(() {
      _memos.removeAt(favOriginalIndices[oldIndex]);
      // 삭제 후 인덱스 재계산 (보이는 즐겨찾기만)
      final newOriginalIndices = <int>[];
      for (int i = 0; i < _memos.length; i++) {
        if (_memos[i].isFavorite && MemoDoneOps.isOpen(_memos[i])) {
          newOriginalIndices.add(i);
        }
      }
      final insertAt = newIndex < newOriginalIndices.length
          ? newOriginalIndices[newIndex]
          : (_memos.isEmpty
                ? 0
                : (newOriginalIndices.isEmpty
                      ? 0
                      : newOriginalIndices.last + 1));
      _memos.insert(insertAt, movedMemo);
    });
    MemoStorage.noteWebWrite();
    _saveMemos(order: [for (final memo in _memos) memo.id]);
  }

  void _onReorderNormal(int oldIndex, int newIndex) {
    _closeAllSwipes();

    // 보이는(휴지통·완료 제외) 일반 항목들의 원본 인덱스 목록.
    final normalOriginalIndices = <int>[];
    for (int i = 0; i < _memos.length; i++) {
      if (!_memos[i].isFavorite && MemoDoneOps.isOpen(_memos[i])) {
        normalOriginalIndices.add(i);
      }
    }

    if (oldIndex < 0 ||
        oldIndex >= normalOriginalIndices.length ||
        newIndex < 0 ||
        newIndex >= normalOriginalIndices.length) {
      return;
    }

    final movedMemo = _memos[normalOriginalIndices[oldIndex]];
    setState(() {
      _memos.removeAt(normalOriginalIndices[oldIndex]);
      final newOriginalIndices = <int>[];
      for (int i = 0; i < _memos.length; i++) {
        if (!_memos[i].isFavorite && MemoDoneOps.isOpen(_memos[i])) {
          newOriginalIndices.add(i);
        }
      }
      final insertAt = newIndex < newOriginalIndices.length
          ? newOriginalIndices[newIndex]
          : (_memos.isEmpty
                ? 0
                : (newOriginalIndices.isEmpty
                      ? _memos.length
                      : newOriginalIndices.last + 1));
      _memos.insert(insertAt, movedMemo);
    });
    MemoStorage.noteWebWrite();
    _saveMemos(order: [for (final memo in _memos) memo.id]);
  }

  @override
  Widget build(BuildContext context) {
    // [요구사항 3] build 시점에 필터링.
    // 휴지통(deletedAt)·완료(doneAt) 메모는 제외 — 완료 메모는 완료 탭에 보인다 (T-261113-024).
    final active = _memos.where(MemoDoneOps.isOpen).toList();
    final favorites = active.where((m) => m.isFavorite).toList();
    final normals = active.where((m) => !m.isFavorite).toList();
    final canEdit = active.isNotEmpty;
    final strings = AppStrings.of(context);
    final palette = AppPalette.of(context);

    return Listener(
      onPointerDown: (event) {
        _buttonTapped = false;
        _pointerDownPos = event.position;
      },
      onPointerUp: (event) {
        final downPos = _pointerDownPos;
        if (downPos == null) return;
        final distance = (event.position - downPos).distance;
        if (distance < _tapTolerance && !_buttonTapped) {
          Future.delayed(Duration.zero, () {
            if (mounted) _closeAllSwipes();
          });
        }
        _pointerDownPos = null;
      },
      behavior: HitTestBehavior.translucent,
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        appBar: AppBar(
          centerTitle: true,
          scrolledUnderElevation: 0,
          surfaceTintColor: Colors.transparent,
          leadingWidth: canEdit ? 90 : null,
          leading: canEdit
              ? Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: GestureDetector(
                      onTap: _toggleEditMode,
                      behavior: HitTestBehavior.opaque,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        alignment: Alignment.center,
                        child: Text(
                          _isEditMode ? AppStrings.of(context).cancel : AppStrings.of(context).edit,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: palette.textSecondary,
                            fontSize: 16,
                          ),
                        ),
                      ),
                    ),
                  ),
                )
              : null,
          // 앱 이름은 본문 상단에 크게 띄운다 (토스톤, T-261028-009).
          actions: [
            if (!_isEditMode)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: IconButton(
                  icon: Icon(Icons.search, color: palette.textSecondary),
                  tooltip: AppStrings.of(context).search,
                  onPressed: _openSearch,
                  style: IconButton.styleFrom(
                    backgroundColor: palette.surface,
                    shape: const CircleBorder(),
                  ),
                ),
              ),
            if (_isEditMode) ...[
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: TextButton(
                  onPressed: active.isEmpty
                      ? null
                      : (_selectedIds.length == active.length
                            ? () => setState(_selectedIds.clear)
                            : _selectAll),
                  style: TextButton.styleFrom(
                    foregroundColor: AppPalette.of(context).accent,
                    disabledForegroundColor: AppPalette.of(context).accent.withValues(
                      alpha: 0.3,
                    ),
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(0, 0),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(
                    (_selectedIds.length == active.length && active.isNotEmpty)
                        ? AppStrings.of(context).deselectAll
                        : AppStrings.of(context).selectAll,
                    style: const TextStyle(fontSize: 16),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 20),
                child: TextButton(
                  onPressed: _selectedIds.isEmpty ? null : _deleteSelected,
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFFE5534B),
                    disabledForegroundColor: const Color(
                      0xFFE5534B,
                    ).withValues(alpha: 0.3),
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(0, 0),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(
                    _selectedIds.isEmpty ? AppStrings.of(context).delete : AppStrings.of(context).deleteWithCount(_selectedIds.length),
                    style: const TextStyle(fontSize: 16),
                  ),
                ),
              ),
            ],
          ],
        ),
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : active.isEmpty
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: _ScreenTitle(strings.appName),
                  ),
                  Expanded(
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.sticky_note_2_outlined,
                            size: 56,
                            color: AppPalette.of(context).accent,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            AppStrings.of(context).emptyMemoHint,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 16,
                              color: palette.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              )
            : Padding(
                padding: const EdgeInsets.only(left: 16, right: 16, bottom: 16),
                // 둥근 카드(16) — 2026-10-28 대종님이 토스톤 목업을 승인하며
                // 2026-08-29 「각지게」 지시를 명시적으로 뒤집음 (T-261028-009).
                child: ClipRect(
                  // 드래그 핸들로 reorder 시 화면 끝에서 자동 스크롤이 먹도록
                  // CustomScrollView + SliverReorderableList 로 구성한다.
                  // (옛 구조: NeverScrollableScrollPhysics 인 ReorderableListView 를
                  //  SingleChildScrollView 안에 중첩 → 드래그 시 항목이 화면 밖으로
                  //  떠도 자동 스크롤 안 됨)
                  child: Listener(
                    onPointerDown: _onPointerDownForDragTracking,
                    onPointerMove: _onPointerMoveForDragTracking,
                    onPointerUp: _onPointerEndForDragTracking,
                    onPointerCancel: _onPointerEndForDragTracking,
                    child: CustomScrollView(
                      controller: _listScrollController,
                      physics: const AlwaysScrollableScrollPhysics(
                        parent: BouncingScrollPhysics(),
                      ),
                      slivers: [
                        SliverToBoxAdapter(child: _ScreenTitle(strings.appName)),
                        if (favorites.isNotEmpty)
                          SliverToBoxAdapter(
                            child: _SectionLabel(strings.favoritesSection),
                          ),
                        if (favorites.isNotEmpty)
                          SliverReorderableList(
                            itemCount: favorites.length,
                            // ignore: deprecated_member_use
                            onReorder: _onReorderFav,
                            onReorderStart: (_) => _reorderDragActive = true,
                            onReorderEnd: (_) => _reorderDragActive = false,
                            proxyDecorator: _dragProxyDecorator,
                            itemBuilder: (context, index) {
                              final memo = favorites[index];
                              return _MemoSwipeItem(
                                key: ValueKey(memo.id),
                                memo: memo,
                                index: index,
                                closeNotifier: _closeSwipeNotifier,
                                onTap: () => _editMemo(memo.id),
                                onDelete: () => _deleteMemo(memo.id),
                                onToggleFavorite: () =>
                                    _toggleFavorite(memo.id),
                                onButtonTapped: _onButtonTapped,
                                onSwipeOpened: _onSwipeOpened,
                                onSwipeClosed: _onSwipeClosed,
                                hasOtherOpen: _hasOtherOpen,
                                closeAllSwipes: _closeAllSwipes,
                                isEditMode: _isEditMode,
                                isSelected: _selectedIds.contains(memo.id),
                                onToggleSelect: () => _toggleSelected(memo.id),
                                checked: _isChecked(memo.id),
                                leaving: _leavingIds.contains(memo.id),
                                reorderLocked: _reorderLocked,
                                onToggleDone: () => _toggleDone(memo.id),
                                onLeft: () => _commitDone(memo.id),
                              );
                            },
                          ),
                        if (normals.isNotEmpty)
                          SliverToBoxAdapter(
                            child: _SectionLabel(strings.memoTab),
                          ),
                        if (normals.isNotEmpty)
                          SliverReorderableList(
                            itemCount: normals.length,
                            // ignore: deprecated_member_use
                            onReorder: _onReorderNormal,
                            onReorderStart: (_) => _reorderDragActive = true,
                            onReorderEnd: (_) => _reorderDragActive = false,
                            proxyDecorator: _dragProxyDecorator,
                            itemBuilder: (context, index) {
                              final memo = normals[index];
                              return _MemoSwipeItem(
                                key: ValueKey(memo.id),
                                memo: memo,
                                index: index,
                                closeNotifier: _closeSwipeNotifier,
                                onTap: () => _editMemo(memo.id),
                                onDelete: () => _deleteMemo(memo.id),
                                onToggleFavorite: () =>
                                    _toggleFavorite(memo.id),
                                onButtonTapped: _onButtonTapped,
                                onSwipeOpened: _onSwipeOpened,
                                onSwipeClosed: _onSwipeClosed,
                                hasOtherOpen: _hasOtherOpen,
                                closeAllSwipes: _closeAllSwipes,
                                isEditMode: _isEditMode,
                                isSelected: _selectedIds.contains(memo.id),
                                onToggleSelect: () => _toggleSelected(memo.id),
                                checked: _isChecked(memo.id),
                                leaving: _leavingIds.contains(memo.id),
                                reorderLocked: _reorderLocked,
                                onToggleDone: () => _toggleDone(memo.id),
                                onLeft: () => _commitDone(memo.id),
                              );
                            },
                          ),
                      ],
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

// --- 스와이프 아이템 위젯 (변경 없음) ---

class _MemoSwipeItem extends StatefulWidget {
  final Memo memo;
  final int index;
  final ValueNotifier<int> closeNotifier;
  final VoidCallback onTap;
  final VoidCallback onDelete;
  final VoidCallback onToggleFavorite;
  final VoidCallback onButtonTapped;
  final void Function(String id) onSwipeOpened;
  final void Function(String id) onSwipeClosed;
  final bool Function(String id) hasOtherOpen;
  final VoidCallback closeAllSwipes;
  final bool isEditMode;
  final bool isSelected;
  final VoidCallback onToggleSelect;

  /// 체크 칸 상태(1초 대기·접히는 중 포함). 체크면 제목에 취소선.
  final bool checked;

  /// true 면 줄이 접히고, 다 접히면 [onLeft].
  final bool leaving;
  final bool reorderLocked;
  final VoidCallback onToggleDone;
  final VoidCallback onLeft;

  const _MemoSwipeItem({
    super.key,
    required this.memo,
    required this.index,
    required this.closeNotifier,
    required this.onTap,
    required this.onDelete,
    required this.onToggleFavorite,
    required this.onButtonTapped,
    required this.onSwipeOpened,
    required this.onSwipeClosed,
    required this.hasOtherOpen,
    required this.closeAllSwipes,
    required this.isEditMode,
    required this.isSelected,
    required this.onToggleSelect,
    required this.checked,
    required this.leaving,
    required this.reorderLocked,
    required this.onToggleDone,
    required this.onLeft,
  });

  @override
  State<_MemoSwipeItem> createState() => _MemoSwipeItemState();
}

class _MemoSwipeItemState extends State<_MemoSwipeItem> {
  double _dragOffset = 0;
  bool _isSnapped = false;
  static const _actionWidth = 68.0;

  @override
  void initState() {
    super.initState();
    widget.closeNotifier.addListener(_onCloseRequested);
  }

  @override
  void dispose() {
    widget.closeNotifier.removeListener(_onCloseRequested);
    super.dispose();
  }

  void _onCloseRequested() {
    if (_isSnapped) {
      setState(() {
        _dragOffset = 0;
        _isSnapped = false;
      });
      widget.onSwipeClosed(widget.memo.id);
    }
  }

  void _onHorizontalDragUpdate(DragUpdateDetails details) {
    setState(() {
      if (_isSnapped) {
        final movingBack =
            (_dragOffset < 0 && details.delta.dx > 0) ||
            (_dragOffset > 0 && details.delta.dx < 0);
        if (movingBack) {
          _isSnapped = false;
        } else {
          return;
        }
      }
      _dragOffset += details.delta.dx;
      _dragOffset = _dragOffset.clamp(-_actionWidth, _actionWidth);
    });
  }

  void _onHorizontalDragEnd(DragEndDetails details) {
    final wasSnapped = _isSnapped;
    setState(() {
      if (_dragOffset < -_actionWidth * 0.4) {
        _dragOffset = -_actionWidth;
        _isSnapped = true;
      } else if (_dragOffset > _actionWidth * 0.4) {
        _dragOffset = _actionWidth;
        _isSnapped = true;
      } else {
        _dragOffset = 0;
        _isSnapped = false;
      }
    });
    if (_isSnapped && !wasSnapped) {
      widget.onSwipeOpened(widget.memo.id);
    } else if (!_isSnapped && wasSnapped) {
      widget.onSwipeClosed(widget.memo.id);
    }
  }

  void _resetSwipe() {
    final wasSnapped = _isSnapped;
    setState(() {
      _dragOffset = 0;
      _isSnapped = false;
    });
    if (wasSnapped) widget.onSwipeClosed(widget.memo.id);
  }

  @override
  Widget build(BuildContext context) {
    // 체크 뒤 1초가 지나면 카드 간격까지 함께 접혀 사라진다 (T-261113-024).
    return CollapseOut(
      collapsing: widget.leaving,
      onCollapsed: widget.onLeft,
      child: _buildCard(context),
    );
  }

  Widget _buildCard(BuildContext context) {
    final palette = AppPalette.of(context);
    // 둥근 카드(T-261028-009): 카드 간격 8, 모서리 16. 스와이프 배경도 같은 모서리로 잘라낸다.
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Stack(
          children: [
            if (_dragOffset > 0)
              Positioned.fill(
                child: Container(
                  color: AppPalette.of(context).accent,
                  alignment: Alignment.centerLeft,
                  child: Listener(
                    onPointerDown: (_) => widget.onButtonTapped(),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        widget.onToggleFavorite();
                        _resetSwipe();
                      },
                      child: SizedBox(
                        width: _actionWidth,
                        child: Center(
                          child: Icon(
                            widget.memo.isFavorite
                                ? Icons.star_outline
                                : Icons.star,
                            color: AppPalette.of(context).onAccent,
                            size: 22,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (_dragOffset < 0)
              Positioned.fill(
                child: Container(
                  // 위 막대 「삭제」·확인창과 같은 삭제색 하나 (T-261204-033, 예전 #B3261E).
                  color: palette.danger,
                  alignment: Alignment.centerRight,
                  child: Listener(
                    onPointerDown: (_) => widget.onButtonTapped(),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        _resetSwipe();
                        widget.onDelete();
                      },
                      child: const SizedBox(
                        width: _actionWidth,
                        child: Center(
                          child: Icon(
                            Icons.delete,
                            color: Colors.white,
                            size: 22,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            GestureDetector(
              onTap: () {
                if (widget.isEditMode) {
                  widget.onToggleSelect();
                  return;
                }
                if (_isSnapped) {
                  _resetSwipe();
                } else if (widget.hasOtherOpen(widget.memo.id)) {
                  widget.closeAllSwipes();
                } else {
                  widget.onTap();
                }
              },
              onHorizontalDragUpdate: widget.isEditMode
                  ? null
                  : _onHorizontalDragUpdate,
              onHorizontalDragEnd: widget.isEditMode
                  ? null
                  : _onHorizontalDragEnd,
              child: AnimatedContainer(
                duration: !_isSnapped && _dragOffset != 0
                    ? Duration.zero
                    : const Duration(milliseconds: 200),
                transform: Matrix4.translationValues(_dragOffset, 0, 0),
                decoration: BoxDecoration(
                  color: palette.surface,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Padding(
                  // 체크 칸(누르는 범위 44, 그림 22)이 왼쪽 끝에 오므로 왼쪽 여백을 줄여
                  // 네모 가장자리가 예전 글자 시작(16)과 비슷한 자리에 오게 한다.
                  padding: EdgeInsets.only(
                    left: widget.isEditMode ? 16 : 4,
                    right: 12,
                  ),
                  child: SizedBox(
                    height: 48,
                    child: Row(
                      children: [
                        if (!widget.isEditMode)
                          MemoDoneCheckbox(
                            key: ValueKey('memo-done-check-${widget.memo.id}'),
                            checked: widget.checked,
                            onTap: widget.onToggleDone,
                            semanticLabel: widget.memo.firstLine,
                          ),
                        if (widget.isEditMode)
                          Padding(
                            padding: const EdgeInsets.only(right: 12),
                            child: Icon(
                              widget.isSelected
                                  ? Icons.radio_button_checked
                                  : Icons.radio_button_unchecked,
                              color: AppPalette.of(context).accent,
                              size: 20,
                            ),
                          ),
                        if (widget.memo.isFavorite)
                          Padding(
                            padding: const EdgeInsets.only(right: 10),
                            child: GestureDetector(
                              onTap: () {
                                widget.onButtonTapped();
                                widget.onTap();
                              },
                              child: Icon(
                                Icons.star,
                                color: AppPalette.of(context).accent,
                                size: 18,
                              ),
                            ),
                          ),
                        if (widget.memo.hasImages && !kIsWeb)
                          Padding(
                            padding: const EdgeInsets.only(right: 10),
                            child: AttachmentThumbnail(
                              fileName: widget.memo.imageFiles.first,
                            ),
                          ),
                        Expanded(
                          child: ValueListenableBuilder<double>(
                            valueListenable:
                                SettingsService.instance.bodyFontSize,
                            builder: (context, bodyFontSize, _) {
                              final scale =
                                  bodyFontSize /
                                  SettingsService.defaultBodyFontSize;
                              return Text(
                                widget.memo.firstLine,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                strutStyle: StrutStyle(
                                  fontSize: 17 * scale,
                                  height: 1.0,
                                  leading: 0,
                                  forceStrutHeight: true,
                                ),
                                style: TextStyle(
                                  color: widget.checked
                                      ? palette.textSecondary
                                      : palette.textPrimary,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 17 * scale,
                                  letterSpacing: -0.2,
                                  height: 1.0,
                                  leadingDistribution:
                                      TextLeadingDistribution.even,
                                  decoration: widget.checked
                                      ? TextDecoration.lineThrough
                                      : null,
                                  decorationColor: palette.textSecondary,
                                ),
                              );
                            },
                          ),
                        ),
                        if (ChecklistText.progressOf(widget.memo.content)
                            case final progress?)
                          Padding(
                            padding: const EdgeInsets.only(left: 8),
                            child: Text(
                              AppStrings.of(context).checklistProgress(
                                progress.done,
                                progress.total,
                              ),
                              style: TextStyle(
                                color: palette.textSecondary,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                height: 1.0,
                              ),
                            ),
                          ),
                        if (!widget.isEditMode)
                          ReorderableDragStartListener(
                            index: widget.index,
                            enabled: !widget.reorderLocked,
                            child: Padding(
                              padding: const EdgeInsets.only(left: 8, right: 8),
                              child: Icon(
                                Icons.drag_handle,
                                color: palette.textSecondary,
                                size: 20,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 본문 상단의 큰 화면 제목 (토스톤).
class _ScreenTitle extends StatelessWidget {
  const _ScreenTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 14),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 24,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.4,
          color: palette.textPrimary,
        ),
      ),
    );
  }
}

/// 「즐겨찾기」「메모」 묶음 라벨.
class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 6, 6, 8),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: palette.textSecondary,
        ),
      ),
    );
  }
}
