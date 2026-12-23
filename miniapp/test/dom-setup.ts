// 화면 시험이 쓰는 브라우저 흉내(happy-dom). react-dom 보다 먼저 불러야 한다.
import { Window } from "happy-dom";

const win = new Window({ url: "http://127.0.0.1/" });
const names = ["document", "location", "history", "HTMLElement", "Element", "Node", "SVGElement", "Event", "KeyboardEvent", "PopStateEvent", "HashChangeEvent", "MutationObserver"] as const;
const put = (key: string, value: unknown) => Object.defineProperty(globalThis, key, { value, configurable: true, writable: true });

put("window", win);
for (const name of names) put(name, win[name]);
put("IS_REACT_ACT_ENVIRONMENT", true);
win.scrollTo = () => {};
