# 공용 톤 고정본 — `tokens.css`

이 폴더의 `tokens.css` 는 회사 공용 톤 파일을 **글자 하나 바꾸지 않고 통째로** 묶은 사본이다. 색·`--tone-*`·공용 부품(`.mb-*`)은 이 파일에만 있고, 화면 스타일(`../styles.css`)은 `var(--이름)` 과 `.mb-*` class 만 쓴다. 값을 골라 베끼지 않는다(회사 규칙: 색 값·`--tone-*` 정의 복사 금지, 통짜 고정본 하나만).

## 출처 기록

아래 여섯 줄 가운데 마지막 변경 커밋·가져온 때 origin/main 끝·sha256·가져온 날 네 줄은 `npm run brand:sync` 가 다시 쓴다. 손으로 고치지 않는다(`npm run brand:check` 가 `sha256` 줄을 읽는다).

- 출처 주소: https://kangdaejong.com/brand/current/tokens.css
- 원본 저장소·경로: `~/kangdaejong-com` 의 `origin/main:public/brand/current/tokens.css`
- 마지막 변경 커밋: a64b7be742fa6bc060eea500cb02d74bdc76f2fe
- 가져온 때 origin/main 끝: 1dd4637770a30135184dfca98d9c2ead01f91a51
- sha256: 8269cda61ef2ea810134fab1b7d04cc47851d5ed33e41dcca5a1d1aa4b0fb3f1
- 가져온 날: 2026-12-23

함께 읽은 문서: `~/kangdaejong-com` `origin/main:docs/company-brand.md` 「공용 톤 파일」 절.

## 묶는 이유

미니앱은 토스 안에서 묶음(.ait)으로 열린다. 실행 중에 kangdaejong.com 에서 CSS 를 읽으면 회사 사이트가 바뀔 때 검수 없이 앱 모양이 바뀌고, 사이트가 안 열릴 때 앱이 맨 모양이 된다. 그래서 원본을 빌드 때 한 번 고정하고, 바꿀 때는 `brand:sync` 로 다시 받아 검수를 거쳐 낸다.

## 쓰는 법

- 확인: `npm run brand:check` — `tokens.css` 의 sha256 이 위 기록과 같은지 본다. `npm run build` 맨 앞에서도 돈다. 손으로 고치면 실패한다.
- 다시 받기: `npm run brand:sync` — `~/kangdaejong-com` 을 `git fetch` 한 뒤 `origin/main` 의 원본을 그대로 받아 `tokens.css` 와 위 기록을 갱신한다(원본 저장소는 fetch 만 하고 고치지 않는다). 다른 곳에 있으면 `KANGDAEJONG_COM_DIR` 로 알려 준다.
- 글꼴: 원본 `--tone-font` 의 첫 글꼴 `Pretendard Variable` 은 npm `pretendard@1.3.9` 가변 글꼴 dynamic subset CSS 로 `src/main.tsx` 에서 묶는다(원본에는 `@font-face` 가 없다).
- 다크 모드는 없다. 원본에 다크 규칙이 없고, 앱은 `data-theme="light"` 와 `color-scheme: only light` 로 기기 설정과 무관하게 밝게 그린다.
