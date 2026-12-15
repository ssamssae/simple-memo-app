# cloudflare 작업 규칙

메모요 웹 서버다. 폰 앱과 동기화하지 않는다. 상세 API·환경값·배포 순서·되돌리기는 `README.md`가 정본이다.

- 이 폴더 밖(`lib/`, `android/`, `ios/`, `pubspec`, 버전, 아이콘)은 수정하지 않는다.
- 배포, wrangler 로그인, D1·KV 생성, Access, DNS, 계정, 유료 요금제로 바꾸기를 하지 않는다.
- `wrangler.toml`에는 바인딩 이름 `DB`, `PHOTOS`와 자리표시 `REPLACE_ME`만 둔다. 실제 id, 메일, 팀 주소를 커밋하지 않는다.
- 메모 내용, 메일, 토큰을 로그에 찍지 않는다.
- `/api/*`는 `functions/api/_middleware.js`를 건너뛰지 않는다. 함수 파일을 `functions/api/` 밖에 두지 않는다.
- 메모 저장은 읽고 나서 쓰는 두 단계로 나누지 않는다. `baseUpdatedAt`이 null이면 없을 때만 넣고, 문자열이면 저장된 `updated_at` 글자가 같을 때만 SQL 한 문장으로 바꾼다.
- 시험은 `cloudflare/`에서 `node --test`다. 패키지를 설치하지 않는다. 외부 접속을 하지 않는다.

## 환경값

`ACCESS_TEAM_DOMAIN`, `ACCESS_AUD`, `ALLOWED_EMAIL`, `DB`, `PHOTOS`. 하나라도 없으면 503.

## API

| 메서드 | 경로 | 결과 |
| --- | --- | --- |
| GET | `/api/memos` | 메모 목록. sort_index 오름차순 |
| PUT | `/api/memos/:id` | 조건부 저장. 충돌 409. 2,000,000바이트 초과 413 |
| DELETE | `/api/memos/:id?baseUpdatedAt=` | 휴지통 메모만 영구삭제 |
| GET·PUT | `/api/attachments/:name` | JPEG. 같은 이름은 유지. 8MB 초과 413 |
| DELETE | `/api/attachments/:name` | 메모가 쓰면 409 |

## 배포와 되돌리기

사람이 한다. 순서는 `README.md`의 「사람이 할 배포 순서」다. D1은 무료 요금제 Time Travel 7일로 되돌린다. KV 사진은 그 방법으로 되돌릴 수 없다.
