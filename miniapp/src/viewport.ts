// 화면 아래 자리 두 가지를 CSS 값으로 알려 준다. 쓰는 곳은 styles.css 의 .bar·.page·.edit·.notice.

type Insets = { bottom: number };
type SafeAreaLike = { get(): Insets; subscribe(handlers: { onEvent: (insets: Insets) => void }): unknown };

const root = () => document.documentElement;

// --safe-bottom = 아이폰 홈 막대 자리. 다른 회사 미니앱과 같은 방법이다.
export function bindSafeBottom(area: SafeAreaLike): void {
  const apply = (bottom: number) => {
    if (Number.isFinite(bottom) && bottom >= 0) root().style.setProperty("--safe-bottom", `${bottom}px`);
  };
  try { apply(area.get().bottom); } catch { /* 처음 값을 못 읽으면 바뀜을 받을 때까지 0 */ }
  try { area.subscribe({ onEvent: ({ bottom }) => apply(bottom) }); } catch { /* 바뀜을 못 받아도 처음 값은 그대로 */ }
}

const KEYBOARD_MIN = 150; // 이보다 적게 줄면 키보드가 아니라 주소 막대 따위로 본다

// 키보드가 올라오면 data-keyboard 를 달고(홈 막대 자리가 필요 없다), 키보드가 화면을 덮는 만큼을 --keyboard 에 적는다.
// 앱이 웹뷰를 키보드만큼 줄여 주면(테란·안드로이드) 덮인 곳이 없어 --keyboard 는 0 이다.
export function bindKeyboard(win: Window): void {
  const view = win.visualViewport;
  let width = 0;
  let tallest = 0;
  const apply = () => {
    if (view && view.scale > 1.01) return; // 두 손가락으로 키운 화면
    const seen = view ? view.height : win.innerHeight;
    if (win.innerWidth !== width) { width = win.innerWidth; tallest = 0; } // 폰을 눕히면 새로 잰다
    tallest = Math.max(tallest, seen);
    const open = tallest - seen > KEYBOARD_MIN;
    const covered = open && view ? Math.max(0, root().clientHeight - view.height - view.offsetTop) : 0;
    root().style.setProperty("--keyboard", `${Math.round(covered)}px`);
    root().toggleAttribute("data-keyboard", open);
  };
  apply();
  win.addEventListener("resize", apply);
  view?.addEventListener("resize", apply);
  view?.addEventListener("scroll", apply);
}
