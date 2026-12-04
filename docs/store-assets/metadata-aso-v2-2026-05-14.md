> 옛 기록(광고·구매 붙기 전 문구) — 지금 콘솔에 쓰지 않는다. 지금 글 = docs/store-assets/metadata.md (T-261204-054)

# 메모요 ASO 강화안 v2 — 2026-05-14

기존 `metadata.md` v1.0.0 (산문 한국어 설명) → ASO 강화 (불릿 + 키워드 + 가치 제안). TC 피드백 1번 ("앱 설명에 키워드 + 기능 불릿 추가") 반영.

2026-06-03 기준 현재 SoT 는 `docs/store-assets/metadata.md` 이다. 이 파일은 v2 Google Play 강화안의 히스토리로 보관하며, Play Console / App Store Connect 복붙용 최신 초안과 "제출하지 않음" 적용 경계는 `metadata.md` 를 따른다.

## 짧은 설명 (Google Play 80자 이내)

```
심플한 다크 메모장 · 메모·노트·메모장 앱. 빠르게 적고 스와이프로 정리.
```

## 긴 설명 (Google Play 4000자 이내)

```
메모요 — 가볍게 쓰고 모으는 다크 메모장

생각이 떠오르는 순간을 놓치지 마세요. 메모요는 꼭 필요한 기능만 담은 미니멀 메모 앱입니다.

■ 핵심 기능
· 제목 없이 본문만 — 빠르게 쓰고 바로 저장
· 다크 모드 전용 — 눈이 편하고 배터리도 절약
· 스와이프 즐겨찾기 — 자주 보는 메모 상단 고정
· 드래그로 순서 변경 — 메모 길게 눌러 자유 정리
· 완전 로컬 저장 — 외부 서버 전송 0, 네트워크 권한 0
· 계정 가입 없음 — 설치 즉시 사용

■ 이런 분께 추천
· 떠오르는 아이디어를 바로 기록하고 싶은 분
· 다크 모드 노트 앱을 찾는 분
· 광고 없는 깔끔한 메모장이 필요한 분
· 개인정보가 외부로 나가지 않는 안전한 메모 앱을 원하는 분

■ 추가 정보
· 데이터 100% 기기 내 저장
· 광고 0, 인앱결제 0
· 계정 가입 / 네트워크 권한 / 개인정보 수집 0

키워드: 메모, 메모장, 노트, 노트 앱, 다크 모드, 심플, 미니멀, 즐겨찾기, 빠른 메모, 메모 정리, 다이어리, 일기, 아이디어, 할 일, 기록

문의: minusbetastudio@gmail.com
개인정보 처리방침: https://ssamssae.github.io/daejong-page/privacy-memoyo.html
```

## 개선 포인트 (vs v1.0.0 산문)

- 첫 줄 가치 제안 + "다크 메모장" 키워드 즉시 매칭
- `■` + `·` 불릿 — 스토어 페이지 가독성
- "이런 분께 추천" 섹션 = 전환율 핵심 (자기 매칭)
- 키워드 라인 자연 배치 (메모/메모장/노트/노트 앱/다이어리/일기/할 일)
- 광고/결제/네트워크 0 = 차별점 강조

## 적용 path

mac mini chatbot 자동 trigger 가 5/12 이슈(`2026-05-12-codex-bidirectional-routing-failure.md`) 로 막힘 — 본진→mac mini Telegram 봇 송신은 봇이 자기 메시지를 polling 결과에서 제외하기 때문. 검증된 path:

1. **강대종 직접** — Play Console → 메모요 → Store listing → ko-KR → 위 짧은 설명 + 긴 설명 paste
2. **mac mini 봇 채팅 paste 운반** — 강대종이 @ssamssae_claw_bot 챗에 본 파일 경로 + "Play Console 적용" 메시지 paste → mac mini Claude Code 가 처리

본 파일이 SoT — Play Console 적용 후 git log 에 적용 기록 추가.
