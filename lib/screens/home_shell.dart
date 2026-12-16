import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../features/memos/screens/done_memos_screen.dart';
import '../features/web/widgets/web_save_notice.dart';
import '../l10n/app_strings.dart';
import '../utils/app_palette.dart';
import '../widgets/ad_banner.dart';
import 'memo_list_screen.dart';
import 'settings_screen.dart';

/// 메모요 루트 셸 — 하단 바텀바(메모 / 새메모 / 완료 / 설정).
///
/// 메모(0)·완료(2)·설정(3)은 IndexedStack 으로 상태를 유지한 채 전환하는 탭이고,
/// '새메모'(1)는 페이지가 아니라 새 메모 편집기를 여는 액션이라
/// 탭 인덱스를 바꾸지 않고 MemoListScreen 의 새 메모 작성을 호출한다.
/// 완료 탭은 T-261113-024 — 따로 있던 할 일 탭(T-261112-052)을 대신한다.
/// 메모 왼쪽 칸을 체크하면 메모가 완료 탭으로 옮겨진다.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  // body 인덱스: 0=메모, 1=완료, 2=설정. (바텀바의 '새메모'는 탭이 아니라 액션)
  int _bodyIndex = 0;
  final GlobalKey<MemoListScreenState> _memoListKey =
      GlobalKey<MemoListScreenState>();
  final GlobalKey<DoneMemosScreenState> _doneKey =
      GlobalKey<DoneMemosScreenState>();

  static const Color _inactive = Color(0xFF8B95A1);

  void _onBarTapped(int barIndex) {
    switch (barIndex) {
      case 0: // 메모
        // 설정 탭에서 백업 복원·휴지통 복구 등으로 메모가 바뀌었을 수 있어
        // 메모 탭으로 돌아올 때 재로드한다.
        if (_bodyIndex != 0) {
          setState(() => _bodyIndex = 0);
          _memoListKey.currentState?.reloadMemos();
        }
        break;
      case 1: // 새메모 (액션 — 탭 전환 X)
        _startNewMemo();
        break;
      case 2: // 완료 — 메모 탭에서 체크했거나 설정에서 복원했을 수 있어 다시 읽는다
        if (_bodyIndex != 1) {
          setState(() => _bodyIndex = 1);
          _doneKey.currentState?.reload();
        }
        break;
      case 3: // 설정
        if (_bodyIndex != 2) setState(() => _bodyIndex = 2);
        break;
    }
  }

  // 설정 탭에서 복원·휴지통 복구로 저장소가 바뀌었을 수 있다. 숨은 메모 목록이
  // 예전 목록에 새 메모를 붙여 저장하면 그 변경이 사라지므로 먼저 다시 읽는다.
  Future<void> _startNewMemo() async {
    final list = _memoListKey.currentState;
    if (list == null) return;
    if (_bodyIndex != 0) await list.reloadMemos();
    await list.startNewMemo();
  }

  @override
  Widget build(BuildContext context) {
    // 바텀바 하이라이트는 메모(0)/완료(2)/설정(3)만. 새메모(1)는 항상 비활성 톤.
    final barCurrent = switch (_bodyIndex) {
      0 => 0,
      1 => 2,
      _ => 3,
    };
    final strings = AppStrings.of(context);
    return WebSaveNotice(
      child: Scaffold(
      body: IndexedStack(
        index: _bodyIndex,
        children: [
          // 한쪽 탭이 완료 표시를 저장하면 다른 쪽이 다시 읽는다 — 1초 대기 중에
          // 탭을 바꿔도 화면이 저장값과 어긋나지 않게.
          MemoListScreen(
            key: _memoListKey,
            onDoneChanged: () => _doneKey.currentState?.reload(),
          ),
          DoneMemosScreen(
            key: _doneKey,
            onChanged: () => _memoListKey.currentState?.reloadMemos(),
          ),
          const SettingsScreen(embedded: true),
        ],
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!kIsWeb) const AdBanner(),
          BottomNavigationBar(
            currentIndex: barCurrent,
            onTap: _onBarTapped,
            type: BottomNavigationBarType.fixed,
            elevation: 0,
            backgroundColor: AppPalette.of(context).navigationBar,
            selectedItemColor: AppPalette.of(context).accent,
            unselectedItemColor: _inactive,
            selectedFontSize: 11,
            unselectedFontSize: 11,
            items: [
              BottomNavigationBarItem(
                icon: const Icon(Icons.sticky_note_2_outlined),
                activeIcon: const Icon(Icons.sticky_note_2),
                label: strings.memoTab,
              ),
              BottomNavigationBarItem(
                // 토스톤: 가운데 '새메모'를 보라 상자 버튼으로 강조. 아이콘은
                // 테스트가 탭하는 add_box_outlined 를 그대로 둔다 (T-261028-009).
                icon: Container(
                  width: 36,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppPalette.of(context).accent,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.add_box_outlined,
                    color: AppPalette.of(context).onAccent,
                    size: 22,
                  ),
                ),
                label: strings.newMemoTab,
              ),
              BottomNavigationBarItem(
                icon: const Icon(Icons.check_circle_outline),
                activeIcon: const Icon(Icons.check_circle),
                label: strings.doneTab,
              ),
              BottomNavigationBarItem(
                icon: const Icon(Icons.settings_outlined),
                activeIcon: const Icon(Icons.settings),
                label: strings.settings,
              ),
            ],
          ),
        ],
        ),
      ),
    );
  }
}
