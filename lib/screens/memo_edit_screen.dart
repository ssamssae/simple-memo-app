import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import '../models/memo.dart';
import '../services/memo_storage.dart';
import '../services/settings_service.dart';
import '../utils/app_palette.dart';
import '../widgets/toss_surface_card.dart';
import '../l10n/app_strings.dart';
import '../features/memos/services/attachment_service.dart';
import '../features/memos/services/attachment_store.dart';
import '../features/memos/services/checklist_newline_formatter.dart';
import '../features/memos/services/checklist_text.dart';
import '../features/memos/widgets/attachment_strip.dart';
import '../features/memos/widgets/attachment_viewer.dart';
import '../features/memos/widgets/checklist_marker_targets.dart';
import '../features/web/widgets/web_save_notice.dart';

class MemoEditScreen extends StatefulWidget {
  final Memo? memo;
  /// 저장 콜백. 쓰는 도중 자동 저장(T-261202-105)으로 같은 메모(같은 id)가 여러 번 올 수
  /// 있다 — 받는 쪽은 id 로 찾아 고쳐야 한다. 취소하면 열 때의 메모가 다시 온다.
  final ValueChanged<Memo>? onSave;

  /// 자동 저장해 둔 새 메모를 다 지우고 나갔을 때, 그 메모 id 로 불린다.
  final ValueChanged<String>? onDiscardNew;
  // 테스트 주입용. null 이면 AttachmentService.production() 을 첫 사용 시 조립한다.
  final AttachmentService? attachmentService;

  /// 글을 쓰다 이만큼 쉬면 자동 저장한다.
  static const Duration autoSaveDelay = Duration(milliseconds: 1500);

  /// VM 위젯 시험이 웹과 같이 충돌 사본 알림을 받게 한다. 폰 빌드는 끄고 둔다.
  @visibleForTesting
  static bool debugListenForWebRewrite = false;

  const MemoEditScreen({
    super.key,
    this.memo,
    this.onSave,
    this.onDiscardNew,
    this.attachmentService,
  });

  @override
  State<MemoEditScreen> createState() => _MemoEditScreenState();
}

class _MemoEditScreenState extends State<MemoEditScreen>
    with WidgetsBindingObserver {
  // 자동 저장 (T-261202-105): 쉬는 동안 기다리는 타이머와, 이번에 마지막으로 넘긴 메모.
  Timer? _autoSaveTimer;
  Memo? _autoSaved;
  late final TextEditingController _contentController;
  final GlobalKey _contentFieldKey = GlobalKey();
  final UndoHistoryController _undoController = UndoHistoryController();
  final ScrollController _contentScrollController = ScrollController();
  // 키보드가 열릴 때만 엔진이 커서를 보이도록 바깥 스크롤을 옮긴다.
  // 닫히면 그 위치를 그대로 둔다. 짧은 메모의 스크롤 범위는 떠 있는 버튼
  // 여백뿐이라, 그 자리에 남으면 첫 줄이 보이는 영역 위로 빠진다 (T-261112-003).
  double? _keyboardBottomInset;
  bool _revealShortMemoScheduled = false;
  // 사진 피커/카메라에서 돌아온 뒤 키보드를 다시 올리기 위한 본문 포커스 핸들
  // (아니키 S24 실기기 피드백 2026-08-30 01:15 「사진 첨부하고 키보드가 바로
  // 나오지 않는 이슈」). 피커 액티비티가 IME 를 내리지만 포커스는 남아 있어
  // requestFocus 만으론 no-op — unfocus 후 다음 프레임에 다시 잡는다.
  final FocusNode _contentFocusNode = FocusNode();
  bool _photoSheetOpen = false;
  bool _isEditing = false;
  bool _popHandled = false;
  Offset? _lastTouchPosition;
  bool _isClampingSelection = false;

  // 첨부 사진 — 화면에 보이는 현재 목록 + 저장/취소 때 확정할 대기 목록 (spec §3.4).
  late final List<String> _imageFiles;
  final List<String> _pendingAdded = [];
  final List<String> _pendingRemoved = [];
  AttachmentService? _defaultService;

  AttachmentService get _attachments =>
      widget.attachmentService ??
      (_defaultService ??= AttachmentService.production());

  AttachmentStore? get _store =>
      widget.attachmentService?.store ?? AttachmentStore.maybeInstance;

  // 「사진 추가」 떠 있는 버튼(small FAB 의 48px 터치 영역)이 본문 오른쪽 아래를 덮는다.
  // 끝 여백으로 마지막 줄을, 커서 아래 여백(기본 20)으로 커서를 버튼 위로 올린다.
  // 끝 여백은 커서 여백보다 작아야 문서 끝 커서가 늘 스크롤 끝에 붙는다 — 같으면
  // 엔터·백스페이스를 번갈아 칠 때 화면이 몇 px 흔들린다 (T-260803-035 프로브).
  static const double _floatingButtonExtent = 48;
  static const double _contentEndPadding = _floatingButtonExtent + 8;
  static const double _caretBottomPadding = _floatingButtonExtent + 20;

  // 토스 카드 안쪽 여백 — 홈 목록·검색·도움말 카드와 같은 16 (T-261101-034, 대종님
  // 「본문 글자가 카드 모서리에 붙어 있다」). 카드 아래쪽 몫은 끝 여백에 포함된다:
  // 스크롤 끝 여백을 이만큼 줄여 마지막 줄 ~ 스크롤 끝 거리를 _contentEndPadding 그대로 둔다.
  static const double _cardPadding = 16;

  // 입력 칸(RenderEditable)은 글자 줄 폭에서 오른쪽에만 커서 자리(커서 2 + 틈 1)를 뺀다.
  // 그래서 같은 16 을 주면 글자 오른쪽 끝이 왼쪽보다 3 더 안쪽이다 → 오른쪽 안쪽 여백에서
  // 그만큼 덜어 좌우 글자 여백을 16 으로 맞춘다(T-261116-034, 대종님 「좌우 여백이 달라」).
  static const double _caretMargin = 3;

  bool _listenWebRewrite = false;

  /// 충돌 사본으로 옮긴 뒤다. 취소·빈 글 이탈이 원본 메모를 다시 저장하면 안 된다.
  bool _conflictCopyKept = false;

  @override
  void initState() {
    super.initState();
    _listenWebRewrite =
        kIsWeb || MemoEditScreen.debugListenForWebRewrite;
    _isEditing = widget.memo != null;
    _imageFiles = List.of(widget.memo?.imageFiles ?? const <String>[]);
    _contentController = TextEditingController(
      text: widget.memo?.content ?? '',
    );
    _contentController.addListener(_clampSelectionTrailingNewline);
    _contentController.addListener(_scheduleAutoSave);
    WidgetsBinding.instance.addObserver(this);
    if (_listenWebRewrite) {
      MemoStorage.webRewrite.addListener(_applyWebRewrite);
    }
    // 「흔들어서 되돌리기」는 없앴다 (T-261203-143): 위 막대의 되돌리기·다시실행과 같은 일이고,
    // 안드로이드에서도 아이폰 모양 창이 떴고, 폰을 들고 걷다가 잘못 뜰 수 있었다.
  }

  @override
  void dispose() {
    if (_listenWebRewrite) {
      MemoStorage.webRewrite.removeListener(_applyWebRewrite);
    }
    WidgetsBinding.instance.removeObserver(this);
    _autoSaveTimer?.cancel();
    _contentController.removeListener(_scheduleAutoSave);
    _contentController.removeListener(_clampSelectionTrailingNewline);
    _contentController.dispose();
    _contentScrollController.dispose();
    _contentFocusNode.dispose();
    _undoController.dispose();
    super.dispose();
  }

  void _toggleMarker(int offset) {
    final value = _contentController.value;
    final next = ChecklistText.toggleCheckedAt(value.text, offset);
    if (next == null) return;
    _contentController.value = value.copyWith(
      text: next,
      composing: TextRange.empty,
    );
  }

  // 선택 양 끝이 "라인 끝의 공백/개행" 영역에 걸쳐 있으면 실제 글자 뒤로
  // 하이라이트가 뻗어 보임. 사용자는 마지막 글자에서 멈추기를 원하므로,
  // 공백(space/tab/CR)과 개행(LF)을 선택 양 끝에서 걷어냄. 단 공백은
  // 바로 뒤가 개행/문서끝 일 때만 (= 실제 라인 끝의 잔여 공백일 때만)
  // 잘라서, 문장 중간의 공백은 건드리지 않음.
  void _clampSelectionTrailingNewline() {
    if (_isClampingSelection) return;
    final v = _contentController.value;
    final sel = v.selection;
    if (!sel.isValid || sel.isCollapsed) return;
    final text = v.text;
    final len = text.length;

    bool isWs(int c) => c == 0x20 || c == 0x09 || c == 0x0D;

    int trimEnd(int end, int lowerBound) {
      while (end > lowerBound && end > 0) {
        final c = text.codeUnitAt(end - 1);
        if (c == 0x0A) {
          end--;
          continue;
        }
        if (isWs(c)) {
          // 공백은 "선택 끝부터 다음 개행/문서끝까지 모두 공백인 경우"만 잘라냄.
          // (라인 중간의 공백은 건드리지 않음)
          var peek = end;
          var allWsToLineEnd = true;
          while (peek < len) {
            final pc = text.codeUnitAt(peek);
            if (pc == 0x0A) break;
            if (!isWs(pc)) {
              allWsToLineEnd = false;
              break;
            }
            peek++;
          }
          if (allWsToLineEnd) {
            end--;
            continue;
          }
        }
        break;
      }
      return end;
    }

    final base = sel.baseOffset;
    final ext = sel.extentOffset;
    int newBase = base;
    int newExt = ext;
    if (ext > base) {
      newExt = trimEnd(ext, base);
    } else if (base > ext) {
      newBase = trimEnd(base, ext);
    }
    // T-260729-026: 선택이 통째로 접히면 clamp 를 포기한다.
    // 이 clamp 의 목적은 "글자 뒤로 하이라이트가 뻗어 보이는 것"을 막는 화면 보정이지
    // 선택을 없애는 것이 아니다. 그런데 선택이 개행·라인끝 공백으로만 이루어져 있으면
    // trimEnd 가 lowerBound 까지 다 걷어내 선택이 0폭이 된다. 그 상태에서 삭제하면
    // 지우려던 빈 줄은 그대로 남고 접힌 자리 **앞 글자**가 지워진다 — 아니키 실기기
    // 제보("줄바꿈 한번 지우면 두번 연속 안 지워짐")의 실체가 이것이다.
    // 사용자가 빈 줄만 골라 잡은 것은 의도된 선택이므로 보정 대상이 아니다.
    if (newBase == newExt) return;
    if (newBase == base && newExt == ext) return;
    _isClampingSelection = true;
    _contentController.value = v.copyWith(
      selection: TextSelection(baseOffset: newBase, extentOffset: newExt),
    );
    _isClampingSelection = false;
  }

  // 라인 끝 잔여 공백(space/tab/CR)은 보이지 않는데도 탭 커서가 그 "중간"에
  // 꽂혀, 지워도 오른쪽 잔여가 남아 재진입마다 부활하는 것처럼 보인다
  // (T-260718-021 실기기 영상 판독). 저장 시 라인별로 걷어낸다 — 문장 중간
  // 공백과 라인 앞 들여쓰기는 보존 (_clampSelectionTrailingNewline 철학과 동일).
  void _applyWebRewrite() {
    final rewrite = MemoStorage.webRewrite.value;
    if (rewrite == null || !mounted) return;
    final currentId = _autoSaved?.id ?? widget.memo?.id;
    if (currentId == null || currentId != rewrite.fromId) return;
    if (rewrite.memo.id == currentId) return;

    final marker = AppStrings.of(context).webConflictMarker;
    final prefix = '$marker\n';
    final value = _contentController.value;
    final alreadyMarked =
        value.text == marker || value.text.startsWith(prefix);
    final nextText = alreadyMarked ? value.text : '$prefix${value.text}';
    final selection = _shiftCaret(
      value.selection,
      nextText.length - value.text.length,
      nextText.length,
    );

    _conflictCopyKept = true;
    // 서버에 저장된 사본만 기준으로 둔다. 입력칸 글을 여기 넣으면
    // 아직 서버에 없는 글자도 「이미 저장됨」이 된다.
    _autoSaved = rewrite.memo;
    final fieldSame = nextText == value.text && selection == value.selection;
    if (!fieldSame) {
      _contentController.value = TextEditingValue(
        text: nextText,
        selection: selection,
        composing: TextRange.empty,
      );
    }
    if (_normalizeContent(_contentController.text) != rewrite.memo.content ||
        !listEquals(_imageFiles, rewrite.memo.imageFiles) ||
        fieldSame) {
      _scheduleAutoSave();
    }
  }

  TextSelection _shiftCaret(TextSelection selection, int delta, int length) {
    if (!selection.isValid) return TextSelection.collapsed(offset: length);
    int shift(int offset) {
      final next = offset + delta;
      if (next < 0) return 0;
      if (next > length) return length;
      return next;
    }

    final base = shift(selection.baseOffset);
    final extent = shift(selection.extentOffset);
    if (base == extent) return TextSelection.collapsed(offset: extent);
    return TextSelection(baseOffset: base, extentOffset: extent);
  }

  String _normalizeContent(String raw) {
    return ChecklistText.normalizeStoredContent(raw);
  }

  Memo? _buildMemo() {
    final content = _normalizeContent(_contentController.text);
    final images = List<String>.unmodifiable(_imageFiles);
    // 본문이 비어도 사진이 있으면 저장 대상 (사진만 있는 메모 허용, 제목은 untitledMemo 폴백).
    if (content.isEmpty && images.isEmpty) return null;

    // 자동 저장한 적이 있으면 그 메모(같은 id)를 이어서 고친다 — 새 메모가 여러 개로 갈라지지 않게.
    final base = _autoSaved ?? (_isEditing ? widget.memo : null);
    if (base != null) {
      return base.copyWith(
        content: content,
        updatedAt: DateTime.now(),
        imageFiles: images,
      );
    } else {
      return Memo.create(content: content, imageFiles: images);
    }
  }

  // 저장 확정 뒤: 이번 세션에서 뺀 기존 파일을 실제로 지운다.
  void _commitPendingRemovals() {
    if (_pendingRemoved.isEmpty) return;
    final removed = List<String>.of(_pendingRemoved);
    _pendingRemoved.clear();
    unawaited(_store?.delete(removed) ?? Future<void>.value());
  }

  // 미저장 이탈: 이번 세션에서 추가한 파일을 지운다 (기존 파일은 손대지 않음).
  void _discardPendingAdded() {
    if (_pendingAdded.isEmpty) return;
    final added = List<String>.of(_pendingAdded);
    _pendingAdded.clear();
    _imageFiles.removeWhere(added.contains);
    unawaited(_store?.delete(added) ?? Future<void>.value());
  }

  // 마지막으로 저장소에 넘긴 모습과 지금이 같으면 고친 것으로 다루지 않는다 —
  // 취소 확인창을 생략하고, 수정 시각(검색 순위·백업 병합 기준)을 바꾸지 않는다.
  // 기준은 자동 저장본, 없으면 열 때의 메모다. 열어 보기만 한 메모는 그대로 「안 고침」.
  // 본문은 저장 때와 같은 정규화로 비교한다: 라인 끝 공백 정리(T-260718-021)는 저장 대상이다.
  bool get _isUnchangedEdit {
    final base = _autoSaved ?? widget.memo;
    if (base == null) return false;
    if (_normalizeContent(_contentController.text) != base.content) {
      return false;
    }
    if (_autoSaved == null) {
      return _pendingAdded.isEmpty && _pendingRemoved.isEmpty;
    }
    return listEquals(_imageFiles, base.imageFiles);
  }

  // --- 자동 저장 (T-261202-105) ---
  // 예전에는 「뒤로」·「저장」·뒤로 가기 때만 저장해서, 쓰는 도중 앱이 정리되면 글이 통째로
  // 사라졌다. 이제는 글을 쓰다 [autoSaveDelay] 만큼 쉬면 저장하고, 앱이 뒤로 갈 때
  // (inactive/hidden/paused/detached) 바로 저장한다. 저장은 늘 onSave 콜백으로 넘긴다.
  void _scheduleAutoSave() {
    if (_popHandled) return;
    _autoSaveTimer?.cancel();
    _autoSaveTimer = null;
    if (_isUnchangedEdit) return;
    _autoSaveTimer = Timer(MemoEditScreen.autoSaveDelay, _autoSaveNow);
  }

  void _autoSaveNow() {
    _autoSaveTimer?.cancel();
    _autoSaveTimer = null;
    if (!mounted || _popHandled || _isUnchangedEdit) return;
    // 비어 있으면 쓰지 않는다 — 빈 메모를 만들거나 기존 메모를 비워 두지 않게.
    final memo = _buildMemo();
    if (memo == null) return;
    _autoSaved = memo;
    // 사진 대기 목록은 건드리지 않는다: 취소하면 원래 메모로 되돌리고 이번에 더한 사진을
    // 지워야 하고, 뺀 사진은 「저장」·나가기 때 지운다.
    widget.onSave?.call(memo);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        _autoSaveNow();
      case AppLifecycleState.resumed:
        break;
    }
  }

  // 자동 저장해 둔 것을 없던 일로 한다: 기존 메모는 열 때 모습으로, 새 메모는 거둔다.
  // 충돌 사본으로 옮긴 뒤에는 원본을 다시 저장하지 않는다. 목록이 서버를 다시 읽은
  // 뒤라, 원본을 저장하면 다른 기기 글을 덮는다. 사본도 지우지 않는다.
  void _revertAutoSave() {
    _autoSaveTimer?.cancel();
    _autoSaveTimer = null;
    final saved = _autoSaved;
    if (saved == null) return;
    _autoSaved = null;
    if (_conflictCopyKept) return;
    final original = widget.memo;
    if (original != null) {
      widget.onSave?.call(original);
    } else {
      widget.onDiscardNew?.call(saved.id);
    }
  }

  void _dispatchSave() {
    _autoSaveTimer?.cancel();
    _autoSaveTimer = null;
    if (_isUnchangedEdit) {
      // 자동 저장본이 이미 지금 모습이다 — 사진 정리만 마저 한다.
      if (_autoSaved != null) {
        _commitPendingRemovals();
        _pendingAdded.clear();
      }
      return;
    }
    final memo = _buildMemo();
    if (memo != null) {
      // 이 뒤의 저장도 같은 메모(같은 id)를 고치게 기준을 남긴다.
      _autoSaved = memo;
      widget.onSave?.call(memo);
      _commitPendingRemovals();
      // 저장된 메모가 참조하는 파일 — 이후 취소가 지우면 안 된다.
      _pendingAdded.clear();
    } else if (_autoSaved != null) {
      // 다 지우고 나간다 — 쓰는 도중 남긴 자동 저장본을 되돌린다(예전처럼 저장 안 함).
      _revertAutoSave();
      _discardPendingAdded();
    }
  }

  void _saveAndPop() {
    _popHandled = true;
    _dispatchSave();
    Navigator.pop(context);
  }

  /// 웹 「저장」은 글이 그대로여도 아직 못 보낸 변경을 다시 보낸다.
  void _flushWebSaveIfUnchanged() {
    if (!kIsWeb || !_isUnchangedEdit) return;
    final memo = _buildMemo() ?? _autoSaved ?? widget.memo;
    if (memo != null) widget.onSave?.call(memo);
  }

  void _saveMemo() {
    if (!_isUnchangedEdit && _buildMemo() == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppStrings.of(context).enterContent)),
      );
      return;
    }
    _popHandled = true;
    _flushWebSaveIfUnchanged();
    _dispatchSave();
    Navigator.pop(context);
  }

  Rect? _shareOriginRect(BuildContext shareContext) {
    final box = shareContext.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  Future<void> _shareMemo(BuildContext shareContext) async {
    final memo = _buildMemo();
    if (memo == null) {
      _snack(AppStrings.of(context).nothingToShare);
      return;
    }
    try {
      final store = _store;
      final files = <XFile>[
        if (store != null)
          for (final name in memo.imageFiles)
            if (store.fileFor(name).existsSync())
              XFile(store.fileFor(name).path, mimeType: 'image/jpeg'),
      ];
      if (files.isEmpty && memo.content.isEmpty) {
        // 사진만 있는 메모인데 파일이 디스크에 없다(백업 복원 등) — 공유할 게 없다.
        // Share.share('') 는 share_plus 의 빈 문자열 assert 를 때려 "공유 실패"로
        // 오분류되므로, 그 경로를 타기 전에 여기서 막는다.
        _snack(AppStrings.of(context).nothingToShare);
        return;
      }
      // Android 는 글+사진 메모면 방식을 먼저 고른다 — 카카오톡 등 일부 수신 앱이
      // ACTION_SEND_MULTIPLE 의 EXTRA_TEXT 를 버려 사진만 도착한다 (아니키 S24 실기기
      // 2026-08-30 01:2x, ㉠ 선택). iOS 는 두 항목이 다 실리므로 그대로.
      // 공유 시트 위치는 시트(await) 전에 계산 — shareContext 를 async gap 뒤에 쓰지 않는다.
      final origin = _shareOriginRect(shareContext);
      var mode = _ShareMode.both;
      if (files.isNotEmpty &&
          memo.content.isNotEmpty &&
          defaultTargetPlatform == TargetPlatform.android) {
        final picked = await _pickShareMode();
        if (picked == null || !mounted) return;
        mode = picked;
      }
      switch (mode) {
        case _ShareMode.textOnly:
          await Share.share(memo.content, subject: memo.title, sharePositionOrigin: origin);
        case _ShareMode.photosOnly:
          await Share.shareXFiles(files, subject: memo.title, sharePositionOrigin: origin);
        case _ShareMode.both:
          if (files.isEmpty) {
            await Share.share(memo.content, subject: memo.title, sharePositionOrigin: origin);
          } else {
            await Share.shareXFiles(
              files,
              text: memo.content.isEmpty ? null : memo.content,
              subject: memo.title,
              sharePositionOrigin: origin,
            );
          }
      }
    } catch (e) {
      if (!mounted) return;
      _snack(AppStrings.of(context).shareFailed(e));
    }
  }

  Future<_ShareMode?> _pickShareMode() {
    final strings = AppStrings.of(context);
    return showCupertinoModalPopup<_ShareMode>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: Text(strings.shareModeTitle),
        message: Text(strings.shareModeHint),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(ctx, _ShareMode.both),
            child: Text(strings.shareBoth),
          ),
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(ctx, _ShareMode.textOnly),
            child: Text(strings.shareTextOnly),
          ),
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(ctx, _ShareMode.photosOnly),
            child: Text(strings.sharePhotosOnly),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          isDefaultAction: true,
          onPressed: () => Navigator.pop(ctx),
          child: Text(strings.cancel),
        ),
      ),
    );
  }

  Future<void> _cancelEdit() async {
    // 자동 저장해 둔 게 있으면 지금 모습이 그것과 같아도 「고친 메모」다 — 취소는 되돌린다.
    if (_autoSaved == null && _isUnchangedEdit) {
      _popHandled = true;
      Navigator.pop(context);
      return;
    }
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text(AppStrings.of(context).discardConfirmTitle),
        content: Text(AppStrings.of(context).discardConfirmBody),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(AppStrings.of(context).keepEditing),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(AppStrings.of(context).cancel),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    _popHandled = true;
    // 쓰는 도중 자동 저장한 것을 열 때 모습으로 되돌린다 (T-261202-105).
    _revertAutoSave();
    _discardPendingAdded();
    Navigator.pop(context);
  }

  void _snack(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _addPhoto() async {
    final strings = AppStrings.of(context);
    if (_imageFiles.length >= AttachmentService.maxImages) {
      _snack(strings.photoLimitReached);
      return;
    }
    // 더블탭 등으로 시트가 겹쳐 뜨는 것을 막는다.
    if (_photoSheetOpen) return;
    _photoSheetOpen = true;
    final _PhotoSource? source;
    try {
      // 붙여넣기는 항상 노출 — 미리 클립보드를 읽어 활성/비활성을 정하면
      // iOS 「붙여넣기 허용?」 시스템 프롬프트가 두 번 뜬다.
      source = await showCupertinoModalPopup<_PhotoSource>(
        context: context,
        builder: (ctx) => CupertinoActionSheet(
          actions: [
            CupertinoActionSheetAction(
              onPressed: () => Navigator.pop(ctx, _PhotoSource.gallery),
              child: Text(strings.fromGallery),
            ),
            CupertinoActionSheetAction(
              onPressed: () => Navigator.pop(ctx, _PhotoSource.camera),
              child: Text(strings.fromCamera),
            ),
            CupertinoActionSheetAction(
              onPressed: () => Navigator.pop(ctx, _PhotoSource.clipboard),
              child: Text(strings.pasteImage),
            ),
          ],
          cancelButton: CupertinoActionSheetAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(ctx),
            child: Text(strings.cancel),
          ),
        ),
      );
    } finally {
      _photoSheetOpen = false;
    }
    if (source == null || !mounted) return;

    final count = _imageFiles.length;
    AttachResult result;
    try {
      result = switch (source) {
        _PhotoSource.gallery => await _attachments.pickFromGallery(count),
        _PhotoSource.camera => await _attachments.takePhoto(count),
        _PhotoSource.clipboard => await _attachments.pasteFromClipboard(count),
      };
    } catch (e) {
      // AttachmentService.production() 이 스토어 미초기화로 던지는 경우 등.
      debugPrint('[MemoEditScreen._addPhoto] $e');
      result = AttachFailed(e);
    }
    if (!mounted) return;

    switch (result) {
      case AttachOk(:final fileName):
        setState(() {
          _imageFiles.add(fileName);
          _pendingAdded.add(fileName);
        });
      case AttachOkMany(:final fileNames, :final truncated, :final failed):
        setState(() {
          _imageFiles.addAll(fileNames);
          _pendingAdded.addAll(fileNames);
        });
        // 피커가 limit 을 못 지켜 뒤를 잘랐으면 「최대 10장」 안내, 일부 실패면 실패 안내.
        if (truncated) {
          _snack(strings.photoLimitReached);
        } else if (failed > 0) {
          _snack(strings.photoAttachFailed);
        }
      case AttachCancelled():
        break;
      case AttachNoImage():
        _snack(strings.noImageInClipboard);
      case AttachLimit():
        _snack(strings.photoLimitReached);
      case AttachPermissionDenied():
        _snack(strings.cameraPermissionDenied);
      case AttachFailed():
        _snack(strings.photoAttachFailed);
    }
    _scheduleAutoSave();
    // 취소든 성공이든 피커에서 돌아오면 바로 이어서 타이핑할 수 있게 키보드 복귀.
    _refocusEditor();
  }

  void _refocusEditor() {
    if (!mounted) return;
    _contentFocusNode.unfocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _contentFocusNode.requestFocus();
    });
  }

  // 이번 세션에서 추가한 파일은 어느 메모도 참조하지 않으므로 즉시 삭제,
  // 기존 파일은 저장 시점까지 보류 (취소하면 복귀).
  void _removePhoto(String fileName) {
    if (!_imageFiles.contains(fileName)) return;
    // 자동 저장본이 이미 가리키는 사진은 바로 지우지 않는다 — 다음 저장 전에 앱이 꺼지면
    // 저장된 메모가 없는 파일을 가리키게 된다. 「저장」·나가기 때 지운다 (T-261202-105).
    final referencedBySaved =
        _autoSaved?.imageFiles.contains(fileName) ?? false;
    setState(() {
      _imageFiles.remove(fileName);
      if (referencedBySaved) {
        _pendingAdded.remove(fileName);
        _pendingRemoved.add(fileName);
      } else if (_pendingAdded.remove(fileName)) {
        unawaited(_store?.delete([fileName]) ?? Future<void>.value());
      } else {
        _pendingRemoved.add(fileName);
      }
    });
    _scheduleAutoSave();
  }

  /// 썸네일 길게 누르기 → 「갤러리에 저장 / 삭제 / 취소」 시트.
  /// (아니키 S24 피드백 2026-08-30 01:2x — 삭제 옆에 갤러리 저장도.)
  Future<void> _showPhotoActions(int index) async {
    if (index < 0 || index >= _imageFiles.length) return;
    final fileName = _imageFiles[index];
    final strings = AppStrings.of(context);
    final action = await showCupertinoModalPopup<_PhotoAction>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        actions: [
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(ctx, _PhotoAction.save),
            child: Text(strings.saveToGallery),
          ),
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, _PhotoAction.delete),
            child: Text(strings.deletePhotoConfirmTitle),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          isDefaultAction: true,
          onPressed: () => Navigator.pop(ctx),
          child: Text(strings.cancel),
        ),
      ),
    );
    if (action == null || !mounted) return;
    switch (action) {
      case _PhotoAction.save:
        await _savePhotoToGallery(fileName);
      case _PhotoAction.delete:
        await _confirmRemovePhoto(_imageFiles.indexOf(fileName));
    }
  }

  Future<void> _savePhotoToGallery(String fileName) async {
    final strings = AppStrings.of(context);
    final SaveToGalleryResult result;
    try {
      result = await _attachments.saveToGallery(fileName);
    } catch (e) {
      debugPrint('[MemoEditScreen._savePhotoToGallery] $e');
      if (mounted) _snack(strings.saveToGalleryFailed);
      return;
    }
    if (!mounted) return;
    switch (result) {
      case SaveOk():
        _snack(strings.savedToGallery);
      case SaveDenied():
        _snack(strings.saveToGalleryDenied);
      case SaveFailed():
        _snack(strings.saveToGalleryFailed);
    }
  }

  Future<void> _confirmRemovePhoto(int index) async {
    if (index < 0 || index >= _imageFiles.length) return;
    final fileName = _imageFiles[index];
    final strings = AppStrings.of(context);
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text(strings.deletePhotoConfirmTitle),
        content: Text(strings.deletePhotoConfirmBody),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(strings.cancel),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(strings.deletePhotoConfirmTitle),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    _removePhoto(fileName);
  }

  void _openViewer(int index) {
    if (_imageFiles.isEmpty || index < 0 || index >= _imageFiles.length) return;
    AttachmentViewer.show(
      context,
      fileNames: List.of(_imageFiles),
      initialIndex: index,
      onDelete: _removePhoto,
      onSave: _savePhotoToGallery,
    );
  }

  Future<void> _handlePasteWithNewline(
    EditableTextState editableTextState,
  ) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text ?? '';
    if (text.isNotEmpty) {
      final insertText = text.endsWith('\n') ? text : '$text\n';
      final value = _contentController.value;
      final sel = value.selection;
      final start = sel.isValid ? sel.start : value.text.length;
      final end = sel.isValid ? sel.end : value.text.length;
      final newText = value.text.replaceRange(start, end, insertText);
      _contentController.value = value.copyWith(
        text: newText,
        selection: TextSelection.collapsed(offset: start + insertText.length),
        composing: TextRange.empty,
      );
    }
    editableTextState.hideToolbar();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    final previous = _keyboardBottomInset;
    _keyboardBottomInset = inset;
    if (previous != null && previous > 0 && inset == 0) {
      _scheduleRevealShortMemo();
    }
  }

  void _scheduleRevealShortMemo() {
    if (_revealShortMemoScheduled) return;
    _revealShortMemoScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _revealShortMemoScheduled = false;
      if (!mounted) return;
      if (MediaQuery.viewInsetsOf(context).bottom > 0) return;
      _revealShortMemoAfterKeyboard();
    });
  }

  void _revealShortMemoAfterKeyboard() {
    if (!_contentScrollController.hasClients) return;
    final position = _contentScrollController.position;
    if (position.pixels <= position.minScrollExtent) return;
    // 본문이 뷰포트에 들어가면 스크롤 범위는 버튼 여백(_contentEndPadding - _cardPadding)뿐이다.
    final slack = _contentEndPadding - _cardPadding;
    if (position.maxScrollExtent > slack + 0.5) return;
    position.jumpTo(position.minScrollExtent);
  }

  void _handleContentPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || !_contentScrollController.hasClients) {
      return;
    }
    final position = _contentScrollController.position;
    final target = (position.pixels + event.scrollDelta.dy)
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble();
    if (target == position.pixels) return;
    position.jumpTo(target);
  }

  Widget _pillButton({
    String? label,
    IconData? icon,
    required Color color,
    required VoidCallback? onTap,
  }) {
    final hasLabel = label != null && label.isNotEmpty;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        alignment: Alignment.center,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (icon != null) Icon(icon, size: 16, color: color),
            if (hasLabel) ...[
              if (icon != null) const SizedBox(width: 4),
              Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(color: color, fontSize: 16),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // 편집 화면의 핵심 동작 「저장」 — 보라(다크는 크림) 면을 꽉 채운 단추 하나 (T-261203-143).
  // 보이는 단추는 34 높이지만, 누르는 영역은 위 막대 높이 전체(예전 _pillButton 과 같은 56)다.
  // 단추 위아래를 조금 빗맞혀 눌러도 저장된다.
  Widget _filledSaveButton(AppPalette palette) {
    return Semantics(
      button: true,
      child: GestureDetector(
        onTap: _saveMemo,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          key: const ValueKey('memo-edit-save-hit'),
          height: kToolbarHeight,
          child: Center(
            widthFactor: 1,
            child: Container(
              key: const ValueKey('memo-edit-save'),
              constraints: const BoxConstraints(minHeight: 34),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: palette.accent,
                borderRadius: BorderRadius.circular(10),
              ),
              // Container 의 alignment 는 위 막대 높이(56)까지 늘어난다 → 글자 크기로 선 Center 로 가운데 둔다.
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: Text(
                  AppStrings.of(context).save,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: palette.onAccent,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final titleText = _isEditing
        ? AppStrings.of(context).editMemoTitle
        : AppStrings.of(context).newMemoTitle;
    final palette = AppPalette.of(context);
    final appBarTheme = Theme.of(context).appBarTheme;
    final baseTitleStyle =
        appBarTheme.titleTextStyle ??
        Theme.of(context).textTheme.titleLarge?.copyWith(
          color: appBarTheme.foregroundColor ?? palette.textPrimary,
        );
    // 헤더·본문·컨트롤이 한 팔레트를 함께 따라간다 (T-260806-011).
    // 종전에는 본문만 다크로 박혀 있고 컨트롤이 흰색 하드코딩이라, 헤더 배경을
    // 테마에 맡기면 라이트에서 흰 글자가 밝은 헤더에 묻혔다. 그래서 헤더까지
    // 다크로 고정해 뒀는데(T-260720-024), 이제 색이 전부 팔레트를 거치므로
    // 그 고정이 필요 없어졌다.
    final titleStyle = baseTitleStyle?.copyWith(
      fontSize: 17,
      color: palette.textPrimary,
    );
    return WebSaveNotice(
      child: PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) return;
        if (_popHandled) return;
        // 시스템 뒤로가기로 나간다 — 화면이 사라지는 동안 앱이 뒤로 가도 다시 저장하지 않게
        // 먼저 막는다(같은 새 메모가 두 개 생기던 것, 아테나 검수 12/02).
        _popHandled = true;
        _dispatchSave();
      },
      child: Scaffold(
        backgroundColor: palette.background,
        appBar: AppBar(
          backgroundColor: palette.background,
          centerTitle: true,
          scrolledUnderElevation: 0,
          surfaceTintColor: Colors.transparent,
          automaticallyImplyLeading: false,
          leadingWidth: 192,
          title: null,
          flexibleSpace: SafeArea(
            child: IgnorePointer(
              child: Container(
                height: kToolbarHeight,
                alignment: Alignment.center,
                child: Text(titleText, style: titleStyle),
              ),
            ),
          ),
          leading: Padding(
            padding: const EdgeInsets.only(left: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // 「뒤로」는 화살표 아이콘이다 — 나가면서 저장한다(자동 저장과 같은 결과).
                // 글자 「뒤로」와 「저장」이 똑같이 저장하고 닫는 단추 두 개로 보였다 (T-261203-143).
                IconButton(
                  icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                  color: palette.textPrimary,
                  tooltip: AppStrings.of(context).back,
                  onPressed: _saveAndPop,
                ),
                if (_isEditing) ...[
                  const SizedBox(width: 6),
                  _pillButton(
                    label: AppStrings.of(context).cancel,
                    color: palette.danger,
                    onTap: _cancelEdit,
                  ),
                ],
                // 새 메모(아직 저장 전)에는 공유할 내용이 없어 공유 버튼 숨김 (아니키 요청)
                if (widget.memo != null) ...[
                  const SizedBox(width: 4),
                  Builder(
                    builder: (shareContext) => IconButton(
                      icon: const Icon(Icons.share, size: 20),
                      padding: EdgeInsets.zero,
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(),
                      color: palette.textPrimary,
                      tooltip: AppStrings.of(context).share,
                      onPressed: () => _shareMemo(shareContext),
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            ValueListenableBuilder<UndoHistoryValue>(
              valueListenable: _undoController,
              builder: (context, value, _) {
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.undo, size: 20),
                      padding: EdgeInsets.zero,
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(),
                      color: value.canUndo
                          ? palette.textPrimary
                          : palette.textPrimary.withValues(alpha: 0.25),
                      onPressed: value.canUndo ? _undoController.undo : null,
                      tooltip: AppStrings.of(context).undoAction,
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      icon: const Icon(Icons.redo, size: 20),
                      padding: EdgeInsets.zero,
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(),
                      color: value.canRedo
                          ? palette.textPrimary
                          : palette.textPrimary.withValues(alpha: 0.25),
                      onPressed: value.canRedo ? _undoController.redo : null,
                      tooltip: AppStrings.of(context).redo,
                    ),
                    const SizedBox(width: 8),
                  ],
                );
              },
            ),
            Padding(
              padding: const EdgeInsets.only(right: 12, left: 0),
              child: _filledSaveButton(palette),
            ),
          ],
        ),
        // 사진 추가 = 오른쪽 아래 떠 있는 작은 버튼. Scaffold 의 FAB 는 키보드 위로
        // 따라 올라온다(bottomNavigationBar 는 키보드 뒤에 깔려 안 보였다 — 아니키
        // 실기기 스크린샷 2026-08-29 21:26, 「떠 있는 float button 이 좋아보이는데」).
        // 원래 AppBar actions 에 있었는데 402pt 폭에서 뒤로·취소·공유 + 되돌리기·
        // 다시실행·저장까지 8개가 되자 가운데 제목과 겹쳤다(21:05 스크린샷).
        // 위 바는 PR 이전 배치 그대로 되돌렸다.
        // 체크리스트 단추는 없앴다 — 메모마다 왼쪽 체크 칸이 생겨 겹친다(대종님 2026-11-13
        // 「체크리스트 버튼은 없애자」, T-261113-032). 옛 메모의 ☐ 줄 표시·누르기는 그대로.
        // 강조색을 꽉 채운 단추는 위 막대 「저장」 하나만 둔다 — 사진 추가는 한 단 뜬 면에
        // 강조색 아이콘 (T-261204-033, 점검 기준표 [8]).
        floatingActionButton: kIsWeb
            ? null
            : FloatingActionButton.small(
          heroTag: null,
          backgroundColor: palette.elevatedSurface,
          foregroundColor: palette.accent,
          tooltip: AppStrings.of(context).addPhoto,
          onPressed: _addPhoto,
          child: const Icon(Icons.add_photo_alternate_outlined, size: 22),
        ),
        body: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragEnd: (details) {
            final v = details.primaryVelocity ?? 0;
            if (v > 600) {
              _saveAndPop();
            }
          },
          child: SafeArea(
            top: false,
            child: Padding(
              // 카드 바깥 여백은 좌우 같게 16 — 메모 목록 화면과 같다(T-261110-016).
              padding: const EdgeInsets.all(16),
              child: LayoutBuilder(
                builder: (context, constraints) => SingleChildScrollView(
                  controller: _contentScrollController,
                  // 카드 아래 안쪽 여백(본문 contentPadding 또는 사진 줄 bottomPadding)과 합쳐
                  // _contentEndPadding — 커서 여백보다 작게 유지한다 (T-260803-035).
                  padding: const EdgeInsets.only(
                    bottom: _contentEndPadding - _cardPadding,
                  ),
                  physics: const AlwaysScrollableScrollPhysics(
                    parent: BouncingScrollPhysics(),
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight,
                    ),
                    child: Listener(
                      onPointerDown: (e) => _lastTouchPosition = e.position,
                      onPointerUp: (e) => _lastTouchPosition = e.position,
                      onPointerSignal: _handleContentPointerSignal,
                      child: TossSurfaceCard(
                        margin: EdgeInsets.zero,
                        clip: false,
                        child: ValueListenableBuilder<double>(
                        valueListenable: SettingsService.instance.bodyFontSize,
                        builder: (context, bodyFontSize, _) => Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // 기존엔 바깥 ConstrainedBox(minHeight: 뷰포트)가 TextField 를 뷰포트
                            // 높이까지 늘려 「본문 아래 빈 곳 탭 → 캐럿」이 됐다. Column 은 자식에
                            // min 0 을 주므로 그 동작이 죽는다 → TextField 에 직접
                            // (뷰포트 − 스트립 높이) minHeight 를 준다. constraints = LayoutBuilder 인자.
                            // 카드 안쪽 여백은 TextField 의 contentPadding 으로 준다 (T-261101-034).
                            // 여백도 입력 칸이라 눌러도 캐럿이 가고, 이 minHeight 계산은 그대로다.
                            Stack(
                              children: [
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                minHeight: math.max(
                                  0.0,
                                  constraints.maxHeight -
                                      (_imageFiles.isNotEmpty
                                          ? AttachmentStrip.totalHeight
                                          : 0),
                                ),
                              ),
                              child: TextField(
                                key: _contentFieldKey,
                                controller: _contentController,
                                inputFormatters: const [ChecklistNewlineFormatter()],
                                focusNode: _contentFocusNode,
                                undoController: _undoController,
                                scrollPadding: const EdgeInsets.fromLTRB(
                                  20,
                                  20,
                                  20,
                                  _caretBottomPadding,
                                ),
                                cursorColor: palette.textPrimary,
                                cursorHeight: bodyFontSize,
                                // 옛 방식 도구는 contextMenuBuilder 를 무시한다. iOS 기본 메뉴를 쓸 수 있는
                                // 기기에서만 새 방식 도구로 바꿔 아래 빌더(기본 메뉴)를 타게 한다(T-261103-009).
                                selectionControls:
                                    SystemContextMenu.isSupported(context)
                                    ? _largeCupertinoSelectionHandleControls
                                    : _largeCupertinoSelectionControls,
                                scrollPhysics:
                                    const NeverScrollableScrollPhysics(),
                                selectionHeightStyle:
                                    ui.BoxHeightStyle.includeLineSpacingMiddle,
                                strutStyle: StrutStyle(
                                  fontSize: bodyFontSize,
                                  height: 1.5,
                                  leading: 0,
                                  forceStrutHeight: true,
                                ),
                                decoration: InputDecoration(
                                  hintText: AppStrings.of(context).contentHint,
                                  hintStyle: TextStyle(
                                    color: palette.textSecondary,
                                  ),
                                  border: InputBorder.none,
                                  isCollapsed: true,
                                  // 사진이 있으면 아래 여백은 사진 줄이 맡는다(본문 ~ 사진 16 그대로).
                                  contentPadding: EdgeInsets.fromLTRB(
                                    _cardPadding,
                                    _cardPadding,
                                    _cardPadding - _caretMargin,
                                    _imageFiles.isEmpty ? _cardPadding : 0,
                                  ),
                                ),
                                style: TextStyle(
                                  color: palette.textPrimary,
                                  fontSize: bodyFontSize,
                                  height: 1.5,
                                  leadingDistribution:
                                      TextLeadingDistribution.even,
                                  letterSpacing: 0.2,
                                  decoration: TextDecoration.none,
                                  decorationColor: Colors.transparent,
                                  decorationThickness: 0,
                                ),
                                // 양쪽 맞춤 — 한글은 줄 끝이 단어 단위로 꺾여 오른쪽 끝이 들쭉날쭉해
                                // 좌우 여백(16)이 달라 보였다(대종님 11/16 「좌우 여백이 달라 균형 맞춰줘」,
                                // T-261116-034). 꺾인 줄만 오른쪽 끝까지 맞추고, 문단 마지막 줄은 그대로 왼쪽.
                                textAlign: TextAlign.justify,
                                maxLines: null,
                                autofocus: !_isEditing,
                                contextMenuBuilder: (context, editableTextState) {
                                  // iOS 16+ = iOS 기본 편집 메뉴. Flutter 가 그린 메뉴의 붙여넣기는 앱이
                                  // 클립보드를 직접 읽어서 iOS 가 매번 허용 창을 띄운다(T-261103-009).
                                  if (SystemContextMenu.isSupportedByField(
                                    editableTextState,
                                  )) {
                                    return SystemContextMenu.editableText(
                                      editableTextState: editableTextState,
                                    );
                                  }
                                  final items =
                                      List<ContextMenuButtonItem>.from(
                                        editableTextState
                                            .contextMenuButtonItems,
                                      );
                                  if (kIsWeb || !Platform.isIOS) {
                                    for (var i = 0; i < items.length; i++) {
                                      if (items[i].type ==
                                          ContextMenuButtonType.paste) {
                                        items[i] = ContextMenuButtonItem(
                                          type: ContextMenuButtonType.paste,
                                          onPressed: () =>
                                              _handlePasteWithNewline(
                                                editableTextState,
                                              ),
                                        );
                                      }
                                    }
                                  }
                                  final sel = editableTextState
                                      .textEditingValue
                                      .selection;
                                  final text =
                                      editableTextState.textEditingValue.text;
                                  items.removeWhere(
                                    (item) =>
                                        item.type ==
                                        ContextMenuButtonType.selectAll,
                                  );
                                  final allSelected =
                                      sel.isValid &&
                                      sel.start == 0 &&
                                      sel.end == text.length;
                                  if (text.isNotEmpty && !allSelected) {
                                    final selectAll = ContextMenuButtonItem(
                                      type: ContextMenuButtonType.selectAll,
                                      // 하드코딩 영어 「Select All」 대신 앱 문구(전체선택)를 쓴다 (T-261203-143).
                                      label: AppStrings.of(context).selectAll,
                                      onPressed: () {
                                        editableTextState.selectAll(
                                          SelectionChangedCause.toolbar,
                                        );
                                      },
                                    );
                                    final pasteIdx = items.indexWhere(
                                      (item) =>
                                          item.type ==
                                          ContextMenuButtonType.paste,
                                    );
                                    if (pasteIdx >= 0) {
                                      items.insert(pasteIdx, selectAll);
                                    } else {
                                      items.add(selectAll);
                                    }
                                  }

                                  var anchors =
                                      editableTextState.contextMenuAnchors;
                                  if (allSelected) {
                                    final s = MediaQuery.of(context).size;
                                    final mid = Offset(
                                      s.width / 2,
                                      s.height / 2,
                                    );
                                    anchors = TextSelectionToolbarAnchors(
                                      primaryAnchor: mid,
                                      secondaryAnchor: mid,
                                    );
                                  } else if (sel.isValid &&
                                      _lastTouchPosition != null) {
                                    anchors = TextSelectionToolbarAnchors(
                                      primaryAnchor: _lastTouchPosition!,
                                      secondaryAnchor: _lastTouchPosition!,
                                    );
                                  }

                                  return AdaptiveTextSelectionToolbar.buttonItems(
                                    anchors: anchors,
                                    buttonItems: items,
                                  );
                                }, // end contextMenuBuilder
                              ), // end TextField
                            ), // end ConstrainedBox
                                Positioned.fill(
                                  child: ChecklistMarkerTargets(
                                    fieldKey: _contentFieldKey,
                                    controller: _contentController,
                                    layoutToken: bodyFontSize,
                                    semanticsLabel: AppStrings.of(context).checklistMark,
                                    onToggle: _toggleMarker,
                                  ),
                                ),
                              ],
                            ),
                            // 사진 0장이면 위젯 자체를 넣지 않는다 → 기존 레이아웃 무변경.
                            if (_imageFiles.isNotEmpty && !kIsWeb)
                              AttachmentStrip(
                                fileNames: _imageFiles,
                                horizontalPadding: _cardPadding,
                                onTap: _openViewer,
                                onLongPress: _showPhotoActions,
                                // 빼기 버튼 = 길게 누르기 → 「사진 삭제」 와 같은 확인창 (T-261101-034).
                                onRemove: _confirmRemovePhoto,
                              ),
                          ],
                        ), // end Column
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
    );
  }
}

class _LargeHandlePainter extends CustomPainter {
  const _LargeHandlePainter(this.color, this.radius);
  final Color color;
  final double radius;
  static const double _overlap = 1.5;

  @override
  void paint(Canvas canvas, Size size) {
    const halfStrokeWidth = 1.0;
    final paint = Paint()..color = color;
    final circle = Rect.fromCircle(
      center: Offset(radius, radius),
      radius: radius,
    );
    final line = Rect.fromPoints(
      Offset(radius - halfStrokeWidth, 2 * radius - _overlap),
      Offset(radius + halfStrokeWidth, size.height),
    );
    final path = Path()
      ..addOval(circle)
      ..addRect(line);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_LargeHandlePainter oldPainter) =>
      color != oldPainter.color || radius != oldPainter.radius;
}

class _LargeCupertinoSelectionControls extends CupertinoTextSelectionControls {
  static const double _radius = 7.0;
  static const double _overlap = 1.5;

  @override
  Size getHandleSize(double textLineHeight) {
    return Size(_radius * 2, textLineHeight + _radius * 2 - _overlap);
  }

  @override
  Widget buildHandle(
    BuildContext context,
    TextSelectionHandleType type,
    double textLineHeight, [
    VoidCallback? onTap,
  ]) {
    final Size desiredSize;
    final Widget handle;
    final Widget customPaint = CustomPaint(
      painter: _LargeHandlePainter(
        CupertinoTheme.of(context).selectionHandleColor,
        _radius,
      ),
    );

    switch (type) {
      case TextSelectionHandleType.left:
        desiredSize = getHandleSize(textLineHeight);
        handle = SizedBox.fromSize(size: desiredSize, child: customPaint);
        return handle;
      case TextSelectionHandleType.right:
        desiredSize = getHandleSize(textLineHeight);
        handle = SizedBox.fromSize(size: desiredSize, child: customPaint);
        return Transform(
          transform: Matrix4.identity()
            ..translateByDouble(
              desiredSize.width / 2,
              desiredSize.height / 2,
              0,
              1,
            )
            ..rotateZ(math.pi)
            ..translateByDouble(
              -desiredSize.width / 2,
              -desiredSize.height / 2,
              0,
              1,
            ),
          child: handle,
        );
      case TextSelectionHandleType.collapsed:
        return SizedBox.fromSize(size: getHandleSize(textLineHeight));
    }
  }

  @override
  Offset getHandleAnchor(TextSelectionHandleType type, double textLineHeight) {
    final Size handleSize = getHandleSize(textLineHeight);
    switch (type) {
      case TextSelectionHandleType.left:
        return Offset(handleSize.width / 2, handleSize.height);
      case TextSelectionHandleType.right:
        return Offset(
          handleSize.width / 2,
          handleSize.height - 2 * _radius + _overlap,
        );
      case TextSelectionHandleType.collapsed:
        return Offset(
          handleSize.width / 2,
          textLineHeight + (handleSize.height - textLineHeight) / 2,
        );
    }
  }
}

final _largeCupertinoSelectionControls = _LargeCupertinoSelectionControls();

/// 같은 큰 손잡이 + contextMenuBuilder 를 쓰는 새 방식 도구 (T-261103-009).
class _LargeCupertinoSelectionHandleControls
    extends _LargeCupertinoSelectionControls
    with TextSelectionHandleControls {}

final _largeCupertinoSelectionHandleControls =
    _LargeCupertinoSelectionHandleControls();

enum _PhotoSource { gallery, camera, clipboard }

/// 썸네일 길게 누르기 시트의 선택지.
enum _PhotoAction { save, delete }

/// Android 글+사진 공유 방식 (카카오톡 등이 사진과 함께 온 글을 버리는 문제 우회).
enum _ShareMode { both, textOnly, photosOnly }
