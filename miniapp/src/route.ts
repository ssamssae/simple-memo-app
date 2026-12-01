// 해시 주소 하나 = 화면 하나. #/ 목록 · #/new 새 메모 · #/memo/<id> 메모 · #/trash 휴지통
export type Route = { name: "list" } | { name: "new" } | { name: "memo"; id: string } | { name: "trash" };

export function parseRoute(hash: string): Route {
  const path = hash.replace(/^#/, "");
  if (path === "/new") return { name: "new" };
  if (path === "/trash") return { name: "trash" };
  const memo = /^\/memo\/([^/]+)$/.exec(path);
  if (memo) return { name: "memo", id: decodeURIComponent(memo[1]) };
  return { name: "list" };
}

export function hrefOf(route: Route): string {
  switch (route.name) {
    case "list": return "#/";
    case "new": return "#/new";
    case "trash": return "#/trash";
    case "memo": return `#/memo/${encodeURIComponent(route.id)}`;
  }
}

// 앱 안 이동은 pushState 로 기록에 { inApp: true } 를 남긴다(뒤로가기 판단용). pushState 는 hashchange 를 안 내서 직접 알린다.
export function navigate(route: Route, options: { replace?: boolean } = {}): void {
  const href = hrefOf(route);
  if (options.replace) history.replaceState(history.state, "", href);
  else history.pushState({ inApp: true }, "", href);
  window.dispatchEvent(new HashChangeEvent("hashchange"));
}

// 뒤로: 이 앱 안에서 들어온 화면이면 한 칸 뒤로(토스 뒤로가기 단추와 같다), 처음부터 이 화면으로 열렸으면 목록으로 바꾼다.
export function back(): void {
  if ((history.state as { inApp?: boolean } | null)?.inApp) history.back();
  else navigate({ name: "list" }, { replace: true });
}
