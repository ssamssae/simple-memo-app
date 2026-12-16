import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../l10n/app_strings.dart';
import '../../../services/memo_storage.dart';
import '../services/web_memo_store.dart';

/// 웹 저장 안내. 목록·완료·검색·휴지통·편집이 각자 감싼다.
/// 먼저 받은 화면만 같은 번호의 알림을 한 번 띄운다.
class WebSaveNotice extends StatefulWidget {
  const WebSaveNotice({super.key, required this.child});

  final Widget child;

  @override
  State<WebSaveNotice> createState() => _WebSaveNoticeState();
}

class _WebSaveNoticeState extends State<WebSaveNotice> {
  static int _shown = 0;

  @override
  void initState() {
    super.initState();
    if (!kIsWeb) return;
    MemoStorage.webNoticeSeq.addListener(_onNotice);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onNotice());
  }

  @override
  void dispose() {
    if (kIsWeb) MemoStorage.webNoticeSeq.removeListener(_onNotice);
    super.dispose();
  }

  void _onNotice() {
    if (!mounted) return;
    final seq = MemoStorage.webNoticeSeq.value;
    final kind = MemoStorage.webNoticeKind;
    if (seq == 0 || kind == null || seq == _shown) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    _shown = seq;
    final strings = AppStrings.of(context);
    final message = switch (kind) {
      WebNoticeKind.saveFailed => strings.webSaveFailed,
      WebNoticeKind.authExpired => strings.webLoginExpiredBody,
      WebNoticeKind.readBlocked => strings.memoReadFailedSaveBlocked,
      WebNoticeKind.conflict => strings.webConflictKept,
    };
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
