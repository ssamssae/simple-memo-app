import "./dom-setup.ts";
import assert from "node:assert/strict";
import { test } from "node:test";
import { bindKeyboard, bindSafeBottom } from "../src/viewport.ts";

const style = (name: string) => document.documentElement.style.getPropertyValue(name);

test("아래 안전 영역: 처음 값과 바뀐 값을 쓰고, 이상한 값·오류는 무시한다", () => {
  let push: (insets: { bottom: number }) => void = () => {};
  bindSafeBottom({ get: () => ({ bottom: 0 }), subscribe: ({ onEvent }) => { push = onEvent; } });
  assert.equal(style("--safe-bottom"), "0px");
  push({ bottom: 34 });
  assert.equal(style("--safe-bottom"), "34px");
  push({ bottom: Number.NaN });
  push({ bottom: -1 });
  assert.equal(style("--safe-bottom"), "34px");
  bindSafeBottom({ get: () => { throw new Error("x"); }, subscribe: () => { throw new Error("x"); } });
  assert.equal(style("--safe-bottom"), "34px");
});

// 화면 크기와 보이는 부분을 마음대로 바꾸는 가짜 창
function fakeWindow(width: number, height: number) {
  const on: Array<() => void> = [];
  const viewport = { height, offsetTop: 0, scale: 1, addEventListener: (_: string, fn: () => void) => { on.push(fn); } };
  const win = { innerWidth: width, innerHeight: height, visualViewport: viewport, addEventListener: (_: string, fn: () => void) => { on.push(fn); } };
  let page = height;
  Object.defineProperty(document.documentElement, "clientHeight", { configurable: true, get: () => page });
  return {
    win: win as unknown as Window,
    show(next: { width?: number; page: number; seen: number; top?: number; scale?: number }) {
      page = next.page;
      win.innerWidth = next.width ?? win.innerWidth;
      win.innerHeight = next.page;
      Object.assign(viewport, { height: next.seen, offsetTop: next.top ?? 0, scale: next.scale ?? 1 });
      for (const fn of on) fn();
    },
  };
}
const state = () => [style("--keyboard"), document.documentElement.hasAttribute("data-keyboard")];

test("키보드: 화면을 덮으면 덮인 만큼 올리고, 앱이 화면을 줄여 주면 올리지 않는다", () => {
  const f = fakeWindow(390, 844);
  bindKeyboard(f.win);
  assert.deepEqual(state(), ["0px", false]);
  f.show({ page: 844, seen: 508 }); // 아이폰 웹뷰: 키보드가 위에 덮인다
  assert.deepEqual(state(), ["336px", true]);
  f.show({ page: 844, seen: 508, top: 100 }); // 덮인 채로 밀려 올라간 화면
  assert.deepEqual(state(), ["236px", true]);
  f.show({ page: 508, seen: 508 }); // 테란·안드로이드: 웹뷰가 키보드만큼 줄어든다
  assert.deepEqual(state(), ["0px", true]);
  f.show({ page: 844, seen: 844 });
  assert.deepEqual(state(), ["0px", false]);
});

test("키보드: 폰을 눕히거나 두 손가락으로 키운 것은 키보드로 보지 않는다", () => {
  const f = fakeWindow(390, 844);
  bindKeyboard(f.win);
  f.show({ width: 844, page: 390, seen: 390 });
  assert.deepEqual(state(), ["0px", false]);
  f.show({ width: 390, page: 844, seen: 844 });
  f.show({ page: 844, seen: 422, scale: 2 });
  assert.deepEqual(state(), ["0px", false]);
});
