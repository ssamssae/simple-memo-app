import { defineConfig } from "@apps-in-toss/web-framework/config";
import { BRAND_PRIMARY } from "./src/brand.ts";

// appName = 콘솔 등록값 memoyo(워크스페이스 60783, 앱 id 54955). 바꾸면 주소(Origin)와 저장소가 달라진다.
// 머리줄 앱 이름·로고는 콘솔 앱 정보(11/29 새 「메」 로고, 검토 통과)를 쓴다 — 옛 7/18 판처럼 번들에 그림을 넣지 않는다.
// withTitle: true 라야 머리줄에 로고·이름이 나온다(12/01 아이폰17 실측: false 면 뒤로 단추만 보임).
export default defineConfig({
  appName: "memoyo",
  brand: { primaryColor: BRAND_PRIMARY },
  permissions: [],
  navigationBar: { withBackButton: true, withHomeButton: false, withTitle: true, transparentBackground: false, theme: "light" },
  webView: { bounces: false, pullToRefreshEnabled: false },
  webBundleDir: "dist",
});
