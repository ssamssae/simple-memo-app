# 메모요 웹 서버

폰 앱과 동기화하지 않는 웹 메모 서버다. 대종님 한 명만 쓴다. 웹은 글만 쓴다(사진 API 는 남아 있으나 화면에서 안 씀). 오프라인 편집은 없다. 주소는 `memo.kangdaejong.com`이다. 비용은 Cloudflare 무료 요금제 안에서 유지한다.

이 폴더는 코드와 로컬 시험까지다. 배포하지 않는다.

Pages 프로젝트 루트는 `cloudflare/`다. 함수는 `functions/`, 정적 파일 자리는 `public/`이다.

## API

모든 `/api/*`는 `functions/api/_middleware.js`를 먼저 탄다. 응답 JSON에는 `Cache-Control: no-store`를 붙인다. 사진 받기(GET)만 JPEG 바이트다.

| 메서드 | 경로 | 성공 | 그 밖 |
| --- | --- | --- | --- |
| GET | `/api/memos` | 200 `{"memos":[{"memo":{...},"sortIndex":1.0}]}`. `sort_index` 오름차순, 같으면 `id` 오름차순. 휴지통 메모도 포함한다. | |
| PUT | `/api/memos/:id` | 200 `{"memo":{...},"sortIndex":1.5}` | 400 형식, 409 충돌, 413 크기 |
| DELETE | `/api/memos/:id?baseUpdatedAt=` | 200 `{"ok":true}` | 409 휴지통이 아니거나 base가 다름 |
| GET | `/api/attachments/:name` | 200 `Content-Type: image/jpeg`, `X-Content-Type-Options: nosniff` | 400 이름, 404 없음 |
| PUT | `/api/attachments/:name` | 200 `{"ok":true}`. 같은 이름이 있으면 내용을 바꾸지 않는다. | 400 이름·JPEG 아님, 413 크기 |
| DELETE | `/api/attachments/:name` | 200 `{"ok":true}` | 409 메모가 쓰는 사진 |

로그인:

| 상태 | 때 |
| --- | --- |
| 503 | `ACCESS_TEAM_DOMAIN`, `ACCESS_AUD`, `ALLOWED_EMAIL`, `DB`, `PHOTOS` 중 하나라도 없음 |
| 401 | 토큰 없음, 서명 실패, `iss` 다름, `aud` 다름, 만료, `nbf`가 미래 |
| 403 | 메일이 `ALLOWED_EMAIL`과 다름(대소문자 무시). PUT·DELETE의 `Origin`이 요청 주소의 출처와 다름 |

PUT 본문:

```json
{"memo":{"id":"...","content":"...","isFavorite":false,"createdAt":"...","updatedAt":"..."},"sortIndex":1.0,"baseUpdatedAt":null}
```

`memo`는 앱 `Memo.toJson()` 객체다. `json` 칸에 그 객체를 그대로 둔다. 모르는 키도 남긴다. 필수 키는 `id`, `content`, `isFavorite`, `createdAt`, `updatedAt`이다. 주소의 id와 `memo.id`가 다르거나 종류가 틀리면 400이다.

`baseUpdatedAt`이 `null`이면 새 메모다. 이미 있으면 저장하지 않는다. 문자열이면 저장된 `updated_at` 글자와 같을 때만 저장한다. 시각 크기는 비교하지 않는다. 확인과 저장은 SQL 한 문장이다. 다르면 409와 서버 메모를 돌려주고, 서버 메모는 바꾸지 않는다.

메모 JSON의 UTF-8 크기가 2,000,000바이트를 넘으면 413이다.

DELETE는 `deleted_at`이 있는 메모만 지운다. `baseUpdatedAt` 글자도 같아야 한다.

사진 이름은 앱 `Memo.isValidImageFileName`과 같다. 첫 글자는 영문·숫자이고, 나머지는 영문·숫자·`.`·`_`·`-`이며, 전체는 128자 이하다. `..`는 거절한다. JPEG는 앞 3바이트가 `FF D8 FF`다. 8MB를 넘으면 413이다.

사진 삭제는 남은 메모(휴지통 포함)의 `images` 배열에 그 이름이 있으면 409이다.

## 환경값

| 이름 | 값 |
| --- | --- |
| `ACCESS_TEAM_DOMAIN` | 팀 호스트만. 예: `team.cloudflareaccess.com`. 스킴과 경로는 넣지 않는다. 인증서 주소는 `https://<값>/cdn-cgi/access/certs`. `iss`는 `https://<값>`. |
| `ACCESS_AUD` | Access 애플리케이션 AUD |
| `ALLOWED_EMAIL` | 허용 메일 한 개 |
| `DB` | D1 바인딩 |
| `PHOTOS` | KV 바인딩 |

`wrangler.toml`의 id·메일·팀 주소는 `REPLACE_ME`다. 실제 값은 저장소에 넣지 않는다.

인증서(JWKS)는 메모리에 1시간 둔다. 토큰의 `kid`를 모르면 한 번만 다시 받는다. 메모 내용, 메일, 토큰은 로그에 찍지 않는다.

## 로컬 시험

패키지를 설치하지 않는다. 외부 접속은 없다. D1은 `node:sqlite`, 로그인은 시험 안에서 만든 RSA 열쇠다.

```bash
node --test
```

이 명령을 `cloudflare/`에서 실행한다. 확인한 Node는 v24.15.0이다. 더 오래된 Node는 미확인이다.

## 배포

이 PR은 아래를 실행하지 않는다. 실제 배포는 사람이 한다. `wrangler.toml`의 `REPLACE_ME`는 저장소에 실제 값으로 바꾸지 않는다.

1. Cloudflare 무료 요금제에서 D1 데이터베이스와 KV 네임스페이스를 만든다. D1 바인딩 이름은 `DB`, KV 바인딩 이름은 `PHOTOS`다.
2. `schema.sql`을 원격 D1에 적용한다.

```bash
npx wrangler d1 execute <DB> --remote --file=schema.sql
```

3. Pages 환경값 5개를 넣는다. `ACCESS_TEAM_DOMAIN`, `ACCESS_AUD`, `ALLOWED_EMAIL`, `DB`, `PHOTOS`.
4. Cloudflare Access에서 애플리케이션을 만든다. 허용 메일은 한 개다. AUD를 복사해 `ACCESS_AUD`에 넣는다.
5. 저장소 루트에서 웹 화면을 빌드해 `cloudflare/public/`에 넣는다.

```bash
bash cloudflare/tools/build_web.sh
```

6. Pages에 올린다.

```bash
npx wrangler pages deploy public --project-name=<이름>
```

이 명령은 `cloudflare/`에서 실행한다. Pages 프로젝트 루트는 `cloudflare/`다.
7. `memo.kangdaejong.com`을 그 Pages 프로젝트에 연결한다.

## 백업 가져오기

이 PR은 아래를 실행하지 않는다. 실제 가져오기는 사람이 한다. 도구는 메모 내용을 찍지 않고 개수만 찍는다. 사진은 넣지 않는다.

1. 아이폰 백업 zip을 푼다. 안에 `memos.json`이 있다.
2. SQL 파일을 만든다. `cloudflare/`에서 실행한다.

```bash
node tools/backup_to_sql.mjs <memos.json 경로> <출력.sql>
```

한 메모는 `INSERT OR IGNORE` 한 줄이다. 다시 넣어도 이미 있는 메모를 덮지 않는다. 필수 키(`id`, `content`, `isFavorite`, `createdAt`, `updatedAt`)가 없거나 JSON이 2,000,000바이트를 넘으면 건너뛴다. `json`·`updated_at`·`deleted_at`은 서버 PUT과 같다. `sort_index`는 `memos.json` 배열 순서대로 1부터 붙인다. 웹 화면은 `sort_index` 오름차순으로 읽으므로 폰 앱 목록과 같은 순서가 된다. 옛 백업의 `todos.json`은 이 도구가 읽지 않는다.

3. 원격 D1에 넣는다.

```bash
npx wrangler d1 execute <DB> --remote --file <sql>
```

## 사람이 할 배포 순서

이 PR은 아래를 실행하지 않는다.

1. Cloudflare 무료 요금제에서 Pages 프로젝트를 만든다. 루트 디렉터리는 `cloudflare/`로 둔다.
2. D1 데이터베이스를 만들고 표를 만든다.

```bash
npx wrangler d1 execute REPLACE_ME --remote --file=schema.sql
```

3. KV 네임스페이스를 만들고 바인딩 이름 `PHOTOS`로 연결한다. D1 바인딩 이름은 `DB`다.
4. Cloudflare Access에서 `memo.kangdaejong.com` 애플리케이션을 만든다. 허용 메일은 한 개다. AUD를 복사한다.
5. Pages 환경값 `ACCESS_TEAM_DOMAIN`, `ACCESS_AUD`, `ALLOWED_EMAIL`을 넣는다. `wrangler.toml`의 `REPLACE_ME`를 저장소에 커밋하지 말고 대시보드나 로컬 비밀로만 바꾼다.
6. DNS로 `memo.kangdaejong.com`을 그 Pages 프로젝트에 연결한다.
7. 사람이 배포한다.

```bash
npx wrangler pages deploy public
```

## 되돌리는 방법

D1 Time Travel은 켜 둔 상태다. 무료 요금제는 7일, 유료 요금제는 30일이다. 이 서버는 무료 요금제를 쓴다. 복원은 그 시각의 데이터베이스로 덮어쓴다. 사람이 시각을 확인한 뒤에만 실행한다.

```bash
npx wrangler d1 time-travel info REPLACE_ME
npx wrangler d1 time-travel restore REPLACE_ME --timestamp=2026-12-15T00:00:00Z
```

위 시각은 형식 예시다. KV 사진은 Time Travel이 없다. 지운 사진은 이 방법으로 돌아오지 않는다. 코드는 git revert로 되돌린다. 이미 배포한 Pages 버전은 배포 기록에서 사람이 이전 배포를 고른다.

근거: Cloudflare D1 문서의 Time Travel 보존 기간(무료 7일). 2026-12-15 조회. 이 계정의 D1이 Time Travel을 쓰는 버전인지는 미확인이다. 복원 명령은 실행하지 않았다.

## 확인 경로

- 사전 조건: `cloudflare/`에서 Node.js로 `node --test`. Access, D1, KV, 배포는 없다.
- 진입: 시험이 `https://memo.example`으로 `/api/*`를 호출한다.
- 조작과 기대: 환경값이 없으면 503. 토큰이 없거나 서명이 틀리거나 aud가 다르거나 만료되거나 nbf가 미래면 401. 메일이 다르면 403. PUT·DELETE의 Origin이 다르면 403. 메모를 넣고 다시 읽으면 본문과 모르는 키가 그대로다. baseUpdatedAt이 다르면 409이고 저장된 메모는 그대로다. 같은 base로 두 번 쓰면 한 번만 200이다. 휴지통이 아닌 메모 삭제는 409다. 사진은 올리고 읽고, 8MB를 넘기면 413, 이름 규칙이 틀리면 400, 메모가 쓰는 사진은 삭제가 409다.
- 확인: 이 작업의 `node --test` 출력. 배포본은 없다.
- 미확인: `memo.kangdaejong.com` 화면, Access 로그인, 원격 D1, 원격 KV.
