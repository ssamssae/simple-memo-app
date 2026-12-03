# 기능 확인 경로

## 출시 앱 점검 고침 (T-261203-143)

- 근거: PR #209(main `92661af`). 바뀐 코드는 `lib/screens/memo_edit_screen.dart`, `ios/Runner/Info.plist`, `ios/Runner.xcodeproj/project.pbxproj`다. 시험은 `test/screens/memo_edit_toolbar_test.dart`, `test/platform/ios_korean_locale_test.dart`다.
- 글자 메뉴: 메모 편집 화면 → 본문 글자를 길게 누름 → 메뉴에 「전체선택」이 보여야 함. 영어 「Select All」은 없어야 함. 「전체선택」은 본문이 있고 전부 선택된 상태가 아닐 때만 나온다.
- iOS 시스템 창 언어: 아이폰(기기 언어 한국어) → 메모 글자를 길게 누름, 또는 사진 추가로 처음 뜨는 사진 권한 창 → iOS 기본 메뉴와 권한 창 단추가 한국어로 보여야 함. 기기 언어가 영어면 영어로 보여야 함. 설정 값은 `developmentRegion = ko`, `knownRegions`에 `ko` 추가, `CFBundleLocalizations` = [`ko`, `en`](ko가 먼저)다.
- 뒤로: 메모 편집 화면 → 위 막대 왼쪽 화살표 아이콘(툴팁 「뒤로」) 누름 → 고친 내용을 저장하고 편집 화면이 닫혀야 함. 글자 「뒤로」 단추는 없어야 함.
- 저장: 메모 편집 화면 → 위 막대 오른쪽 「저장」 누름 → 저장하고 편집 화면이 닫혀야 함. 단추는 강조색 면을 꽉 채운 단추 하나다. 라이트는 보라 `#7C5CFF` 면에 흰 글자, 다크는 크림 `#FDE3A0` 면에 진한 글자 `#1F1606`이다. 보이는 단추 높이는 34~40이다.
- 저장 누르는 영역: 메모 편집 화면 → 「저장」 단추 위아래 바로 바깥 누름 → 저장돼야 함. 누르는 영역은 위 막대 높이 전체(56)다.
- 빈 새 메모: 새 메모 → 아무것도 쓰지 않고 「저장」 누름 → 「내용을 입력해주세요.」 안내가 보이고 편집 화면은 닫히지 않아야 함.
- 흔들기: 메모 편집 화면 → 글을 쓰고 폰을 흔듦 → 되돌리기 창이 뜨지 않아야 함. 되돌리기는 위 막대의 「실행취소」·「다시실행」 아이콘으로 한다. iOS 시스템 흔들기 창도 꺼져 있다(`ios/Runner/AppDelegate.swift`의 `applicationSupportsShakeToEdit = false`).
- 센서 패키지 정리(T-261203-158): 저장소 → `grep -rn sensors_plus lib test` 실행 → 결과가 0줄이어야 함. 흔들기를 없앤 뒤 쓰는 곳이 없어 `pubspec.yaml`·`pubspec.lock`에서 `sensors_plus`·`sensors_plus_platform_interface`를 뺐다. 화면 변화는 없다. `ios/Podfile.lock`에는 아직 `sensors_plus` 줄이 남아 있다. 맥에서 `pod install`을 돌린 뒤 그 줄이 빠지는지 확인해야 한다(미확인). `macos/Podfile.lock`에는 처음부터 `sensors_plus` 줄이 없다.
- 점검 기준표 [8] 예외: 크림 라이트·크림 다크는 대종님 결정(T-261108-003·T-261113-029)으로 유지
- 확인 근거: PR #209는 2026-12-03 WSL Flutter 3.47.8에서 `flutter analyze` 문제 없음, `flutter test` 769개 통과·8개 건너뜀으로 확인했다. 센서 패키지 정리는 T-261203-158 PR의 검증 출력과 연결한다.
- 미확인: 아이폰·안드로이드 실기기에서 시스템 메뉴·권한 창 언어, 저장 단추 가장자리 누름, 흔들기를 확인하지 않았다. 실기기 확인은 스토어 제출 단계에서 한다.

## 현재 스토어 스크린샷 (T-261105-008)

- 2026-11-07 기준 출시본은 1.0.25(53)이다. 뜻으로 찾기는 오프보딩된 상태다. 아래 2026-10월 뜻 검색 항목은 당시 검증 이력이며 현재 제공 기능 안내가 아니다.
- 경로: 예시 메모 목록 → 새 메모 입력, 설정 → 백업 & 복원. 촬영 하니스는 실제 MemoApp과 네이티브 버전 정보를 사용한다. 설정에서 삭제된 메뉴가 없어야 하며 백업 하단은 v1.0.25여야 한다.
- 검증: iOS 27.0 iPhone 시뮬레이터 12장, Android 14 격리 에뮬레이터 한국어 4장. 버전/빌드·메뉴 부재 검사 통과. 16장 육안 검사와 OCR 대조. 원본은 예시 데이터·기존 광고 제거 상태이며 결제·계정·Drive 작업은 실행하지 않았다.
- 업로드 경로·규격·해시·재현 명령은 [스크린샷 안내](../store/screenshots/ko/README.md)와 [매니페스트](../store/screenshots/current-manifest.json)에 있다. 저장소 변경은 스토어 업로드나 심사를 자동 실행하지 않는다. Play는 미리보기 승인 뒤, iOS는 다음 버전 제출 때 반영한다.

## 시작 화면 색상 (T-261105-022)

- 경로: 앱을 완전히 닫은 뒤 실행 → 네이티브 시작 배경 → 아이콘과 앱 이름 → 온보딩 또는 메모 목록. 라이트·다크 설정 모두 크림색 `#FFF8E7` 배경을 사용한다. 기존 노란 아이콘 아래 이름은 짙은 보라색 `#4A3266`으로 표시한다. 아이콘 크기·표시 시간·화면 이동 조건은 그대로다.
- 네이티브 설정: Android 배경은 `pubspec.yaml`의 `flutter_native_splash`에서 생성한다. Android 12 이상과 야간 리소스도 같은 색이다. iOS는 별도 관리하는 `ios/Runner/Base.lproj/LaunchScreen.storyboard`의 sRGB 배경을 함께 바꾼다. 시작 화면의 상태 표시줄은 어두운 글자를 사용한다.
- 확인: 2026-11-05 macOS, Flutter 3.47.8 / Dart 3.13.7. 실제 `MemoApp`을 위젯 렌더러로 캡처했다. 한국어·다크 390×844와 영어·라이트 320×568에서 아이콘·이름·여백을 확인했다. 캡처는 실기기 화면이 아니며 시스템 상태 표시줄은 포함하지 않는다. 근거: `/Users/user/reports/T-261105-022/splash-ko.png`, `splash-en.png`.
- 검사: `flutter analyze --no-pub` 오류 없음. `flutter test --no-pub` 564개 통과·7개 건너뜀. 기존 `test/splash_icon_matches_app_icon_test.dart`로 시작 그림과 앱 아이콘 일치를 확인했다. `xcrun ibtool --compile <출력경로> ios/Runner/Base.lproj/LaunchScreen.storyboard` 통과.
- 미확인: iOS·Android 실기기의 실제 시작 전환과 시스템 상태 표시줄. Android SDK가 없어 네이티브 Android 빌드는 실행하지 않았다. 앱 버전은 1.0.24+52로 유지한다. 스토어 배포는 포함하지 않는다. 현재 유일한 CI는 PR analyze/test이며 머지는 앱 배포를 실행하지 않는다.

## 본문 노란 톤 (T-261108-003)

- 원인: 기본 테마는 시스템이다. 기기가 다크이면 본문은 순검정 `#000000` 바탕, 회색 `#2C2C2E` 카드, 흰 글자다. 시작 화면은 테마와 따로 크림 `#FFF8E7`이다.
- 경로: 저장한 테마가 없으면 라이트로 연다. 기기 다크여도 목록·편집·검색·설정은 크림 바탕 `#FFF8E7`, 연노랑 카드 `#FFEFC2`, 진한 글자 `#191F28`, 보라 강조 `#7C5CFF`다. 설정에서 시스템을 고르면 기기 밝기를 따른다. 기기 라이트는 보라 라이트, 기기 다크는 검정·회색이다. 다크를 고르면 검정·회색이다. 라이트를 고르면 위 크림 톤이다.
- 확인: 2026-11-08 macOS, Flutter 3.47.8 / Dart 3.13.7. `flutter analyze --no-pub` 오류 없음. `flutter test --no-pub` 565개 통과·7개 건너뜀. 위젯 렌더로 밝은 환경과 시스템 다크에서 기본 테마의 목록·편집·검색·설정을 찍었다. 두 환경의 그림은 바이트가 같다. 바탕 픽셀 `#FFF8E7`, 편집 카드 픽셀 `#FFEFC2`. 합성 문구만 넣었다. 근거: `/Users/user/reports/T-261108-003/bright-list.png`, `bright-editor.png`, `bright-search.png`, `bright-settings.png`, `system-dark-list.png`, `pixels.txt`.
- 미확인: iOS 시뮬레이터 런타임이 없어 시뮬레이터와 실기기는 열지 않았다. 위젯 렌더는 테스트 글꼴이라 한글 글리프가 아니다. 하단 탭을 붙인 셸 화면은 찍지 않았다. 탭 바탕은 같은 크림 토큰을 쓴다. 저장소에 `theme_mode=system` 또는 `dark`가 있는 기기는 이번 기본값의 대상이 아니다.

## 알림 닫힘·사용감 개선 (T-261022-006)

- 알림 경로(r1): 메모 목록 → 메모 삭제 → 「메모를 삭제했습니다 · 실행 취소」. 설정 → 백업 & 복원 → 복원 또는 파일에서 복원 → 「메모 N개 가져왔습니다 · 되돌리기」. 일반 모드에서 두 알림은 5초 뒤 닫혀야 한다. 닫기 아이콘으로 즉시 닫을 수 있어야 한다. 닫기는 되돌리기를 실행하지 않는다. 화면 읽기 기능이 켜져 있으면 알림은 직접 닫을 때까지 남는다. 앞 알림이 닫힌 뒤 다음 알림이 표시되어야 한다.
- 재발 방지: `lib/`의 액션 SnackBar는 `persist:`를 지정해야 한다. Flutter 3.29부터 액션 SnackBar의 기본값은 닫히지 않는 것이다. 정적 검사가 지정 누락을 찾는다.
- 화면 이탈 경로(r2): 설정 → 백업 & 복원 → 지금 백업 → 업로드 중 뒤로 가기. 업로드가 끝나면 「Drive 백업을 시작합니다」 알림이 결과 알림으로 바뀌어야 한다. 성공하면 마지막 백업 시각이 기록되어야 한다. 복원 → Drive 다운로드 중 뒤로 가기 → 설정 화면에 결과 알림과 되돌리기가 표시되어야 한다. 복원 직후 화면을 나가서 되돌리기를 눌러도 이전 메모로 돌아가야 한다.
- 저장 보존 경로(r3): 설정 → 휴지통 → 메모 복구, 또는 설정 → 백업 & 복원 → 복원 → 설정 탭에서 하단 「새메모」 → 저장. 복구·복원한 메모가 그대로 남아야 한다. 메모 삭제 알림의 「실행 취소」를 다른 화면에서 눌러도 그사이 바뀐 저장 내용이 남아야 한다.
- 열어 보기 경로(r4): 메모 목록 → 기존 메모 열기 → 고치지 않고 취소. 확인창 없이 닫혀야 한다. 고치지 않고 뒤로·저장·시스템 뒤로로 나가면 저장하지 않아야 한다. 저장된 수정 시각은 그대로여야 한다. 본문이나 사진을 바꾼 뒤 취소하면 기존 확인창이 떠야 한다. 라인 끝 공백 정리는 계속 저장 대상이다.
- 긴 메모 입력 경로(r5): 화면보다 긴 메모 열기 → 키보드를 올리고 끝에 이어 쓰기. 커서와 마지막 줄 끝 글자가 「사진 추가」 떠 있는 버튼 위에 보여야 한다. 키보드 없이 끝까지 내려도 마지막 줄이 버튼 위에 있어야 한다. 짧은 메모의 처음 배치와 빈 곳 눌러 커서 두기는 그대로다. 엔터·백스페이스를 번갈아 쳐도 화면이 흔들리지 않아야 한다(T-260803-035 프로브).
- 자동 검사: `flutter test test/screens/action_snackbar_dismiss_test.dart test/screens/backup_leave_screen_test.dart test/screens/memo_list_stale_save_test.dart test/screens/memo_edit_no_change_test.dart test/screens/memo_edit_fab_clearance_test.dart test/screens/memo_edit_backspace_enter_drift_repro_test.dart`.
- 근거: 2026-10-22, macOS Flutter 3.44.0 / Dart 3.12.0 위젯 검사. r1 수정 전에는 두 알림이 30초 뒤에도 남았다. 그동안 다음 알림은 대기열에 머물러 표시되지 않았다. r2 수정 전에는 백업 중 화면을 나가면 시작 알림이 30초 동안 남았다. 결과 알림과 마지막 백업 시각은 기록되지 않았다. 화면을 나간 뒤 되돌리기를 누르면 `setState() called after dispose()` 오류가 나고 메모가 그대로였다. r3 수정 전에는 숨은 메모 목록이 예전 목록을 저장했다. 그래서 복원한 메모가 사라졌고, 휴지통에서 복구한 메모는 다시 휴지통으로 돌아갔다. r4 수정 전에는 열어 보기만 해도 취소 확인창이 떴다. 뒤로 가기만 해도 수정 시각이 현재 시각으로 바뀌었다. 수정 시각은 검색 순위와 백업 병합에서 최신 판정 기준이다. r5 수정 전에는 390×844 화면에서 키보드(336)를 올리고 끝에 쓰면 커서(y 469~489)가 버튼(y 444~492) 밑에 있었다.
- 미확인: iPhone·Android 실기기 조작, 실제 키보드 높이, 실제 Google Drive 업로드·다운로드, VoiceOver·TalkBack 실제 동작은 실행하지 않았다. 위젯 검사는 가짜 업로드·다운로드와 `accessibleNavigation` 값을 주입한다. 앱 버전 변경과 스토어 배포는 이 작업에 포함하지 않는다. 스토어 앱(iOS 1.0.20·Play 1.0.19)에는 이 수정과 #146이 아직 없다.

## 검색 결과·편집 보존·Drive 백업 목록 (T-261016-044)

- 사전 조건: 활성 메모와 휴지통 메모를 함께 저장한다. 뜻 검색 검사는 지연 응답이 가능한 가짜 엔진을 사용한다. Drive 검사는 JSON·ZIP 백업을 여러 페이지로 나누는 가짜 HTTP 응답을 사용한다. 실제 Drive 조작에는 Google 로그인이 필요하다.
- 검색 경로: 메모 목록 → 검색 → 검색어 입력 → 키워드 검색 또는 뜻으로 찾기. 휴지통 메모는 결과와 새 색인 대상에서 제외한다. 이미 색인된 휴지통 메모도 결과에서 제외한다. 검색 후에도 저장된 휴지통 메모와 목록 순서는 유지한다.
- 입력 경로: 뜻 검색 응답 대기 중 새 검색어 입력 → 이전 응답 도착 → 새 응답 도착. 이전 응답은 결과를 바꾸지 않아야 한다. 입력 직후 검색 방식을 바꿔도 같은 검색을 두 번 시작하지 않아야 한다.
- 편집 경로: 검색 응답 대기 중 결과 메모 열기 → 본문 수정 → 저장 → 이전 검색의 색인 저장 완료. 수정한 본문은 유지한다. 검색 화면을 닫은 뒤 도착한 저장 요청은 무시한다. 입력 직후 메모를 열었다 돌아오면 입력창의 현재 검색어를 사용한다.
- 미리보기 경로: 검색어 앞뒤에 이모지가 있는 긴 본문 검색. 발췌 경계에서 이모지의 UTF-16 문자 쌍이 잘리지 않아야 한다. 하이라이트는 검색어를 가리켜야 한다. 결합 이모지 전체의 자소 경계는 이 검사의 대상이 아니다.
- Drive 경로: 설정 → 백업 & 복원 → 복원 → Drive 백업 선택. 목록은 빈 중간 페이지가 있어도 다음 페이지를 읽어야 한다. 지금 백업 뒤 보관 정리는 전체 목록을 읽은 뒤 오래된 백업부터 삭제해야 한다. 최신 7개는 남겨야 한다. 다음 페이지를 읽지 못하면 삭제를 시작하지 않아야 한다.
- 자동 검사: `flutter test test/screens/search_screen_test.dart test/screens/search_screen_semantic_test.dart test/screens/search_screen_race_test.dart test/search_service_test.dart test/features/memos/semantic_search_service_test.dart test/services/drive_backup_pagination_test.dart`. 기존 Drive 백업·복원과 색인 회귀 검사도 실행한다.
- 확인 근거: 2026-10-16, Linux Flutter 3.44.0 / Dart 3.12.0. 각 회차에서 실패를 재현한 뒤 수정했다. 위젯·서비스 검사와 PR의 analyze/test 결과를 근거로 삼는다. Drive 페이지 형식은 [공식 files.list 문서](https://developers.google.com/workspace/drive/api/reference/rest/v3/files/list)를 참조한다.
- 미확인: iPhone 실기기, 실제 온디바이스 모델 추론, 실제 Google Drive 목록·삭제는 실행하지 않았다. 운영 메모·백업 파일은 사용하지 않았다. 머지의 배포 효과는 아래 기존 기록과 같으며 앱 배포는 포함하지 않는다.

## 백업 완료 알림과 뜻 검색 설정 (T-261016-042)

- 사전 조건: 활성 메모가 있는 기기. 실제 Drive 백업에는 Google 로그인이 필요하다. 아래 위젯 검사는 업로드와 모델 관리자를 주입하며 운영 메모·모델 파일을 사용하지 않는다.
- 백업 경로: 설정 → 백업 & 복원 → 지금 백업 → 성공 알림. `Memoyo 폴더 열기`를 누르지 않아도 일반 모드에서는 4초 뒤 알림이 닫혀야 한다. 닫기 아이콘으로 즉시 닫을 수 있어야 한다. 설정으로 돌아와도 알림이 계속 남으면 실패다.
- 접근성: 화면 읽기 기능이 켜진 상태에서 표시한 성공 알림은 자동으로 닫히지 않는다. 폴더 버튼과 닫기 아이콘으로 사용자가 처리할 시간을 보장한다.
- 뜻 검색 경로: 설정 → 뜻 검색. 설치된 경우 요약에는 오프라인 검색 상태와 용량이 표시된다. 행을 누르면 모델명·라이선스·저장소·파일 정보를 확인할 수 있다. 상세의 모델 삭제 → 확인창에서 취소하면 설치 상태가 유지된다. 최종 삭제를 누른 경우에만 모델 삭제를 요청한다. 기존 메모는 삭제 대상이 아니다.
- 확인창이 열린 동안 설정 화면이 제거되거나 모델 관리자가 교체되면 이전 설치·삭제 확인으로 실행하지 않는다. 320×568 화면·글자 배율 2배에서도 한국어·영어 확인창 내용은 스크롤할 수 있어야 한다. 취소·확인 버튼이 화면 안에 있어야 한다.
- 자동 검사: `flutter test test/screens/backup_restore_screen_test.dart test/widgets/mini_lm_model_settings_tile_test.dart test/features/memos/semantic_search_exposure_test.dart test/l10n/english_locale_smoke_test.dart`. 노출 보호 검사에 대한 반례는 `flutter test --dart-define=MEMOYO_SEMANTIC_SEARCH=false test/features/memos/semantic_search_exposure_test.dart`로 확인한다. 잠금 상태에서도 기존 모델의 삭제 확인 경로는 남아야 한다.
- 근거: 2026-10-16, Linux의 Flutter 3.44.0 / Dart 3.12.0 위젯 검사. 알림 자동 닫힘·수동 닫기, 상세 이동, 이전 확인 대상 보호, 영어 큰 글씨 넘침을 재현한 뒤 수정했다. 변경 검증 결과는 해당 PR의 CI와 연결한다.
- 미확인: iPhone 실기기 조작, 실제 Google Drive 업로드, 실제 모델 설치·삭제는 이 검사의 대상이 아니다. 앱 버전 변경·스토어 업로드는 별도 작업이다.
- 머지 효과: 저장소의 유일한 GitHub workflow는 PR의 analyze/test를 실행한다. 머지는 스토어 배포를 실행하지 않는다. workflow가 바뀌면 다시 확인한다.

## 1.0.20 이름과 스크린샷 (T-261011-058)

- 앱 UI는 한국어·영어를 지원한다. 스토어 이름은 ko=메모요, ja·en-US=Memoyo다. 일본어 페이지는 영어 UI에 일본어 예시 메모를 넣은 화면을 사용한다. 설명에 지원 언어와 스크린샷 언어를 명시한다.
- 캡처: macOS에서 `flutter test test/store_capture_test.dart --dart-define=STORE_CAPTURE=true --dart-define=STORE_CAPTURE_LOCALE=en-US`를 실행한다. `ja`로 한 번 더 실행한다. 기본 테스트에서는 캡처를 건너뛴다.
- 산출물: `fastlane/screenshots/<locale>/iPhone 6.9 Display/`의 3장. 1320×2868 크기로 실제 MemoApp의 메모 목록·새 메모·백업을 렌더링한다. 앱 화면을 별도로 재작성하거나 운영 메모를 읽지 않는다. 예시 메모와 광고 제거 구매자 상태를 사용한다.
- 범위: iOS 시뮬레이터 런타임 부재로 Flutter 위젯 렌더러와 로컬 시스템 글꼴을 사용했다. 실기기 캡처·키보드·광고·결제·Google 로그인 검증은 아니다. PNG 인코딩에서 불투명 픽셀을 유지하며 알파 채널만 제거한다. 글자 누락·잘림·언어·화면 내용을 6장 모두 육안 검수한다.
- 업로드: 승인된 build-lease에서 asc-deliver.py의 `--locale <locale> --screenshots`를 실행한다. 이름·설명·스크린샷 개수·해시와 ASC `assetDeliveryState=COMPLETE`를 재조회한다.
- 빌드: 기존 TestFlight 1.0.20(46), source 8302a173c, IPA SHA-256 22403f877238537c53d94f22df4c46f41953b2db3311b13cc4ceb6df6a88638f를 재사용한다. 해당 소스부터 현재 main까지 변경은 스토어 메타데이터뿐이다. pubspec을 이미 업로드된 1.0.20+46으로 맞췄다.
- 제출: 사용자 현재 대화의 진행 승인을 적용한다. 기존 AFTER_APPROVAL 정책을 유지한다. 제출 완료와 Apple 승인·실제 출시는 구분한다. API 재조회·이미지·검사 근거는 `/Users/user/reports/T-261011-058/`에 기록한다.
- 저장소 머지는 ASC 업로드·심사 제출을 자동 실행하지 않는다.
