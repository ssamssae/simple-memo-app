import 'package:flutter/foundation.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../features/memos/widgets/attachment_thumbnail.dart';
import '../features/web/widgets/web_save_notice.dart';
import '../l10n/app_strings.dart';
import '../models/memo.dart';
import '../services/memo_storage.dart';
import '../utils/app_palette.dart';
import '../widgets/toss_surface_card.dart';
import '../widgets/version_footer.dart';

// 휴지통 화면. 삭제된(soft-delete) 메모를 수동 복구·영구삭제·비우기 전까지 보관.
// 저장소는 기존 단일 'memos' blob 그대로 — 활성/휴지통이 한 리스트, deletedAt 으로 구분.
class TrashScreen extends StatefulWidget {
  const TrashScreen({super.key});

  @override
  State<TrashScreen> createState() => _TrashScreenState();
}

class _TrashScreenState extends State<TrashScreen> {
  List<Memo> _trash = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    if (kIsWeb) MemoStorage.webListEpoch.addListener(_onWebList);
    _loadTrash();
  }

  @override
  void dispose() {
    if (kIsWeb) MemoStorage.webListEpoch.removeListener(_onWebList);
    super.dispose();
  }

  void _onWebList() {
    if (!mounted) return;
    final trash = MemoStorage.webVisibleMemos()
        .where((m) => m.deletedAt != null)
        .toList()
      ..sort((a, b) => b.deletedAt!.compareTo(a.deletedAt!));
    setState(() {
      _trash = trash;
      _isLoading = false;
    });
  }

  Future<void> _loadTrash() async {
    final all = await MemoStorage.loadMemos();
    final trash = all.where((m) => m.deletedAt != null).toList()
      // 최근 삭제가 위 (deletedAt 내림차순).
      ..sort((a, b) => b.deletedAt!.compareTo(a.deletedAt!));
    if (!mounted) return;
    setState(() {
      _trash = trash;
      _isLoading = false;
    });
  }

  // 복구: deletedAt 만 지운다 → 다음 일반 리스트 로드 시 그룹 위치로 복귀.
  Future<void> _restore(Memo memo) async {
    if (kIsWeb) {
      final saved = await MemoStorage.saveWebChanges(
        changed: [memo.copyWith(deletedAt: null)],
        flagsOnly: true,
      );
      await _loadTrash();
      if (!mounted || !saved) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppStrings.of(context).memoRestored)),
      );
      return;
    }
    final all = await MemoStorage.loadMemos();
    final i = all.indexWhere((m) => m.id == memo.id);
    if (i != -1) {
      all[i] = all[i].copyWith(deletedAt: null);
      await MemoStorage.saveMemos(all);
    }
    await _loadTrash();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(AppStrings.of(context).memoRestored)),
    );
  }

  // 즉시 영구삭제: 저장소에서 실제 제거(비가역). action sheet 가 확인 게이트.
  // 첨부 파일 삭제까지 MemoStorage 펀넬이 맡는다 (T-260829-022).
  Future<void> _deleteForever(Memo memo) async {
    await MemoStorage.deleteForever({memo.id});
    await _loadTrash();
  }

  // 휴지통 비우기: 휴지통 항목 전체 영구삭제. 활성 메모(deletedAt == null)는 무변경.
  Future<void> _emptyTrash() async {
    await MemoStorage.emptyTrash();
    await _loadTrash();
  }

  Future<void> _showItemActions(Memo memo) async {
    final action = await showCupertinoModalPopup<String>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: Text(memo.firstLine),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(ctx, 'restore'),
            child: Text(AppStrings.of(context).restoreAction),
          ),
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, 'delete'),
            child: Text(AppStrings.of(context).purgeNow),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(ctx, null),
          child: Text(AppStrings.of(context).cancel),
        ),
      ),
    );
    if (action == 'restore') {
      await _restore(memo);
    } else if (action == 'delete') {
      await _deleteForever(memo);
    }
  }

  Future<void> _confirmEmptyTrash() async {
    final palette = AppPalette.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: palette.elevatedSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(TossSurfaceCard.radius),
        ),
        title: Text(
          AppStrings.of(context).emptyTrashTitle,
          style: TextStyle(color: palette.textPrimary),
        ),
        content: Text(
          AppStrings.of(context).emptyTrashConfirm(_trash.length),
          style: TextStyle(color: palette.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            style: TextButton.styleFrom(foregroundColor: palette.textSecondary),
            child: Text(AppStrings.of(context).cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: palette.danger),
            child: Text(AppStrings.of(context).emptyTrashAction),
          ),
        ],
      ),
    );
    if (confirmed == true) await _emptyTrash();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return WebSaveNotice(
      child: Scaffold(
      backgroundColor: palette.background,
      bottomNavigationBar: const SafeArea(child: VersionFooter()),
      appBar: AppBar(
        backgroundColor: palette.background,
        foregroundColor: palette.textPrimary,
        centerTitle: true,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        title: Text(
          AppStrings.of(context).trash,
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: palette.textPrimary,
          ),
        ),
        actions: [
          if (_trash.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: TextButton(
                onPressed: _confirmEmptyTrash,
                style: TextButton.styleFrom(
                  foregroundColor: palette.danger,
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(0, 0),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(
                  AppStrings.of(context).emptyTrashAction,
                  style: const TextStyle(fontSize: 16),
                ),
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: _isLoading
            ? Center(child: CircularProgressIndicator(color: palette.accent))
            : _trash.isEmpty
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.delete_outline, size: 56, color: palette.accent),
                    const SizedBox(height: 12),
                    Text(
                      AppStrings.of(context).trashEmptyHint,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 16,
                        color: palette.textSecondary,
                      ),
                    ),
                  ],
                ),
              )
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                itemCount: _trash.length,
                itemBuilder: (context, index) {
                  final memo = _trash[index];
                  return TossSurfaceCard(
                    child: ListTile(
                      leading: memo.hasImages && !kIsWeb
                          ? AttachmentThumbnail(fileName: memo.imageFiles.first)
                          : null,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                      ),
                      title: Text(
                        memo.firstLine,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.textPrimary,
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        AppStrings.of(context).keptInTrashHint,
                        style: TextStyle(
                          color: palette.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                      trailing: Icon(
                        Icons.more_horiz,
                        color: palette.textSecondary,
                      ),
                      onTap: () => _showItemActions(memo),
                    ),
                  );
                },
              ),
        ),
      ),
    );
  }
}
