# web 작업 규칙

브라우저용 메모 저장이다. 폰 앱 저장(`lib/services/memo_storage.dart` 의 SharedPreferences 길)과 섞지 않는다.

- 새 웹 전용 코드는 이 폴더에 둔다. `lib/screens`, `lib/services`, `lib/models`, `lib/widgets` 로 옮기지 않는다.
- 서버 계약은 `cloudflare/README.md` 다. 이 폴더에서 `cloudflare/` 를 고치지 않는다.
- 주소는 같은 출처의 `/api/…` 만 쓴다. 메일, 토큰, 메모 본문을 로그에 찍지 않는다.
- 읽기에 성공한 적이 없으면 저장 요청을 보내지 않는다.
- `409` 는 덮어쓰지 않는다. 글을 고친 409 는 서버 메모와 `(충돌 사본)` 을 둘 다 남긴다. 글이 안 바뀐 표시 변경의 409 는 사본을 만들지 않고, 서버 글에 그 표시만 얹어 한 번 더 보낸다.
- 휴지통이 아닌 메모는 목록에 없어도 `DELETE` 하지 않는다.
- `images` 와 모르는 JSON 키를 저장 때 버리지 않는다.
- 광고, 결제, 리뷰, 드라이브·iCloud, 사진 단추, MiniLM 은 웹에서 부르지 않는다. 그 코드는 각 화면의 `kIsWeb` 분기이고, 이 폴더로 옮기지 않는다.
