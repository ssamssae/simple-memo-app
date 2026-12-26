// 켜 둔 채 날이 바뀌면 목록의 「오늘」「어제」가 다시 그려진다(T-261226-106).
import "./dom-setup.ts";
import assert from "node:assert/strict";
import { afterEach, test, type TestContext } from "node:test";
import { act } from "react";
import { createRoot, type Root } from "react-dom/client";
import App from "../src/App.tsx";
import { MemosProvider } from "../src/memos-context.tsx";
import type { MemoRecord } from "../src/memo.ts";
import type { AsyncKV } from "../src/store.ts";

let root: Root | null = null;
let writes = 0;

const memo = (id: string, content: string, at: string, more: Partial<MemoRecord> = {}): MemoRecord =>
  ({ id, content, isFavorite: false, createdAt: at, updatedAt: at, ...more }) as MemoRecord;
const MEMOS = [
  memo("a", "송년 모임", "2026-12-31T20:00:00.000"),
  memo("b", "장보기", "2026-12-30T20:00:00.000"),
  memo("c", "버린 글", "2026-12-31T20:00:00.000", { deletedAt: "2026-12-31T21:00:00.000" }),
];

/** 12월 31일 밤 11시 58분에 연다. */
async function open(t: TestContext, hash = "#/") {
  t.mock.timers.enable({ apis: ["setTimeout", "setInterval", "Date"], now: new Date(2026, 11, 31, 23, 58) });
  writes = 0;
  const raw = JSON.stringify(MEMOS);
  const native: AsyncKV = { getItem: async (key) => (key === "memos" ? raw : null), setItem: async () => { writes += 1; } };
  history.replaceState(null, "", hash);
  const host = document.body.appendChild(document.createElement("div"));
  root = createRoot(host);
  await act(async () => { root?.render(<MemosProvider native={native} local={null} blocked={null}><App /></MemosProvider>); });
}

afterEach(async () => {
  await act(async () => { root?.unmount(); });
  root = null;
  document.body.innerHTML = "";
});

const days = () => [...document.querySelectorAll(".row-sub")].map((el) => el.textContent);

for (const [name, wake] of [
  ["visibilitychange", () => document.dispatchEvent(new Event("visibilitychange"))],
  ["focus", () => window.dispatchEvent(new Event("focus"))],
  ["pageshow", () => window.dispatchEvent(new Event("pageshow"))],
] as const) {
  test(`돌아왔다는 알림이 ${name} 하나만 와도 날짜 말이 바뀐다`, async (t) => {
    await open(t);
    assert.deepEqual(days(), ["오늘", "어제"]);
    t.mock.timers.setTime(new Date(2027, 0, 1, 8).getTime());
    await act(async () => { wake(); });
    assert.deepEqual(days(), ["어제", "2026년 12월 30일"]);
    assert.equal(writes, 0);
  });
}

test("보고 있는 채로 자정을 넘기면 날짜 말이 바뀐다", async (t) => {
  await open(t);
  await act(async () => { t.mock.timers.tick(119_000); });
  assert.deepEqual(days(), ["오늘", "어제"]);
  await act(async () => { t.mock.timers.tick(11_000); });
  assert.deepEqual(days(), ["어제", "2026년 12월 30일"]);
  // 다음 자정에도 바뀐다.
  await act(async () => { t.mock.timers.tick(86_400_000); });
  assert.deepEqual(days(), ["2026년 12월 31일", "2026년 12월 30일"]);
  assert.equal(writes, 0);
});

test("폰이 자는 동안 시계만 넘어가고 알림이 하나도 없어도 10초 안에 바뀐다", async (t) => {
  await open(t);
  t.mock.timers.setTime(new Date(2027, 0, 1, 8).getTime());
  await act(async () => { t.mock.timers.tick(10_000); });
  assert.deepEqual(days(), ["어제", "2026년 12월 30일"]);
});

test("휴지통의 지운 날도 바뀐다", async (t) => {
  await open(t, "#/trash");
  assert.deepEqual(days(), ["오늘 지움"]);
  t.mock.timers.setTime(new Date(2027, 0, 1, 8).getTime());
  await act(async () => { window.dispatchEvent(new Event("focus")); });
  assert.deepEqual(days(), ["어제 지움"]);
});

test("날짜 말만 바뀌고, 찾던 글·커서·줄은 그대로다", async (t) => {
  await open(t);
  const input = document.querySelector("input");
  assert.ok(input);
  await act(async () => {
    Object.getOwnPropertyDescriptor(Object.getPrototypeOf(input) as object, "value")?.set?.call(input, "모임");
    input.dispatchEvent(new Event("input", { bubbles: true }));
  });
  input.focus();
  input.setSelectionRange(1, 1);
  const row = document.querySelector(".row");
  t.mock.timers.setTime(new Date(2027, 0, 1, 8).getTime());
  await act(async () => { document.dispatchEvent(new Event("visibilitychange")); });
  assert.deepEqual(days(), ["어제"]);
  assert.equal(document.querySelector("input"), input);
  assert.equal(document.activeElement, input);
  assert.equal(input.value, "모임");
  assert.equal(input.selectionStart, 1);
  assert.equal(document.querySelector(".row"), row);
});

test("쓰던 글은 날이 바뀌어도 그대로고, 더 치지 않으면 저장하지 않는다", async (t) => {
  await open(t, "#/memo/a");
  const area = document.querySelector("textarea");
  assert.ok(area);
  area.focus();
  area.setSelectionRange(2, 2);
  t.mock.timers.setTime(new Date(2027, 0, 1, 8).getTime());
  await act(async () => {
    document.dispatchEvent(new Event("visibilitychange"));
    window.dispatchEvent(new Event("focus"));
    t.mock.timers.tick(120_000);
  });
  assert.equal(document.querySelector("textarea"), area);
  assert.equal(area.value, "송년 모임");
  assert.equal(area.selectionStart, 2);
  assert.equal(document.activeElement, area);
  assert.equal(writes, 0);
});

test("쓰기 화면으로 가면 날 보기도 멈춘다", async (t) => {
  await open(t);
  const stopped = t.mock.method(globalThis, "clearInterval");
  const removed = t.mock.method(window, "removeEventListener");
  await act(async () => { history.pushState({ inApp: true }, "", "#/memo/a"); window.dispatchEvent(new HashChangeEvent("hashchange")); });
  assert.ok(document.querySelector("textarea"));
  assert.equal(stopped.mock.callCount(), 1);
  const names = removed.mock.calls.map((call) => String(call.arguments[0]));
  assert.ok(names.includes("focus") && names.includes("pageshow"));
});
