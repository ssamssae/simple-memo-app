import "./dom-setup.ts";
import assert from "node:assert/strict";
import { afterEach, test } from "node:test";
import { act } from "react";
import { createRoot, type Root } from "react-dom/client";
import App from "../src/App.tsx";
import { MemosProvider } from "../src/memos-context.tsx";
import type { MemoRecord } from "../src/memo.ts";
import type { AsyncKV } from "../src/store.ts";
import { FLUTTER_RAW } from "./fixtures.ts";

const LATE = 700; // 저절로 저장(0.4초)이 끝날 만큼
const wait = (ms: number) => act(async () => { await new Promise((r) => setTimeout(r, ms)); });
let root: Root | null = null;

function phone(raw: string | null) {
  const box = { raw, failSet: false, failGet: false, writes: 0 };
  const native: AsyncKV = {
    getItem: async (key) => { if (box.failGet) throw new Error("get"); return key === "memos" ? box.raw : null; },
    setItem: async (key, value) => { if (box.failSet) throw new Error("set"); assert.equal(key, "memos"); box.raw = value; box.writes += 1; },
  };
  return { box, native, memos: () => JSON.parse(box.raw ?? "[]") as MemoRecord[] };
}

async function open(raw: string | null, hash = "#/", setup: (p: ReturnType<typeof phone>) => void = () => {}) {
  const p = phone(raw);
  setup(p);
  history.replaceState(null, "", "#/");
  if (hash !== "#/") history.pushState({ inApp: true }, "", hash);
  const host = document.body.appendChild(document.createElement("div"));
  root = createRoot(host);
  await act(async () => { root?.render(<MemosProvider native={p.native} local={null} blocked={null}><App /></MemosProvider>); });
  return p;
}

afterEach(async () => {
  await act(async () => { root?.unmount(); });
  root = null;
  document.body.innerHTML = "";
});

const text = () => (document.body.textContent ?? "").replace(/\s+/g, " ");
const nameOf = (el: Element) => (el.getAttribute("aria-label") ?? el.textContent ?? "").trim();
const buttons = (name: string) => [...document.querySelectorAll("button")].filter((b) => nameOf(b) === name) as HTMLButtonElement[];
const button = (name: string, nth = 0) => { const found = buttons(name).at(nth); assert.ok(found, `단추 「${name}」`); return found; };
const press = (el: HTMLElement) => act(async () => { el.click(); });
const key = (name: string) => act(async () => { (document.activeElement ?? document.body).dispatchEvent(new KeyboardEvent("keydown", { key: name, bubbles: true, cancelable: true })); });
const dialog = () => document.querySelector('[role="alertdialog"]');
const row = (title: string) => { const found = [...document.querySelectorAll<HTMLButtonElement>(".row-open")].find((b) => b.textContent?.startsWith(title)); assert.ok(found, `줄 「${title}」`); return found; };
const goBack = () => act(async () => { history.back(); await new Promise((r) => setTimeout(r, 20)); });
async function type(el: HTMLInputElement | HTMLTextAreaElement, value: string) {
  const proto = Object.getPrototypeOf(el) as object;
  await act(async () => {
    Object.getOwnPropertyDescriptor(proto, "value")?.set?.call(el, value);
    el.dispatchEvent(new Event("input", { bubbles: true }));
  });
}
const area = () => { const el = document.querySelector("textarea"); assert.ok(el); return el; };

test("옛 플러터 판이 저장한 글이 그대로 보인다: 개수·묶음·이름·미리보기, 저장소에는 안 쓴다", async () => {
  const p = await open(FLUTTER_RAW);
  assert.match(text(), /메모 3개/);
  assert.deepEqual([...document.querySelectorAll("h2")].map((h) => h.textContent), ["즐겨찾기", "메모"]);
  assert.deepEqual([...document.querySelectorAll(".row-title")].map((t) => t.textContent), ["읽을 책 목록", "장보기", "새 메모"]);
  assert.match(row("장보기").textContent ?? "", /우유, 계란 두부/);
  assert.equal(p.box.raw, FLUTTER_RAW);
  assert.equal(p.box.writes, 0);
});

test("검색: 적은 말이 든 메모만, 없으면 알려 주고, 지우기 단추로 되돌린다", async () => {
  await open(FLUTTER_RAW);
  const input = document.querySelector("input");
  assert.equal(input?.getAttribute("aria-label"), "메모 검색");
  assert.equal(buttons("검색어 지우기").length, 0);
  await type(input!, "계란");
  assert.deepEqual([...document.querySelectorAll(".row-title")].map((t) => t.textContent), ["장보기"]);
  await type(input!, "없는말");
  assert.match(text(), /「없는말」 들어간 메모가 없어요/);
  await press(button("검색어 지우기"));
  assert.equal(document.querySelectorAll(".row-title").length, 3);
  assert.equal(document.activeElement, input);
});

test("별 단추는 메모를 열지 않고 즐겨찾기만 바꾼다(고친 시각·모르는 칸 그대로)", async () => {
  const p = await open(FLUTTER_RAW);
  const star = button("즐겨찾기 빼기");
  assert.equal(star.getAttribute("aria-pressed"), "true");
  assert.equal(star.closest(".row-open"), null);
  await press(star);
  assert.equal(location.hash, "#/");
  assert.equal(buttons("즐겨찾기 빼기").length, 0);
  const before = (JSON.parse(FLUTTER_RAW) as MemoRecord[]).map((m) => (m.isFavorite ? { ...m, isFavorite: false } : m));
  assert.deepEqual(p.memos(), before);
});

test("줄을 누르면 메모가 열리고, 적는 대로 저장한 뒤 「저장됨」, 뒤로 가면 목록", async () => {
  const p = await open(FLUTTER_RAW);
  await press(row("장보기"));
  assert.equal(area().value, "장보기\n우유, 계란\n\n두부");
  await type(area(), "장보기\n두부만");
  assert.doesNotMatch(text(), /저장됨/);
  await wait(LATE);
  assert.match(text(), /✓ 저장됨/);
  assert.equal(p.memos()[0].content, "장보기\n두부만");
  assert.equal(p.memos()[0].createdAt, "2026-07-23T22:41:54.123456");
  await goBack();
  assert.match(text(), /메모 3개/);
});

test("저장이 실패하면 「저장됨」이라고 하지 않고 알려 준다", async () => {
  await open(FLUTTER_RAW, "#/memo/8f0c6a3e-1b2d-4c5e-9f00-aa11bb22cc33", (p) => { p.box.failSet = true; });
  await type(area(), "못 남는 글");
  await wait(LATE);
  assert.match(text(), /저장하지 못했어요/);
  assert.doesNotMatch(text(), /저장됨/);
});

test("새 메모: 글 칸에 커서, 빈 채로 나가면 안 남고, 적고 「다 썼어요」 하면 바로 남는다", async () => {
  const p = await open(FLUTTER_RAW);
  await press(button("새 메모 쓰기"));
  assert.equal(document.activeElement, area());
  assert.equal(button("휴지통").disabled, true);
  await press(button("다 썼어요"));
  await wait(20);
  assert.equal(p.box.writes, 0);
  await press(button("새 메모 쓰기"));
  await type(area(), "방금 적은 글");
  await press(button("다 썼어요"));
  await wait(20);
  assert.equal(p.memos()[0].content, "방금 적은 글");
  assert.match(text(), /메모 4개/);
});

test("휴지통으로 옮기면 알림이 뜨고, 「되돌리기」를 누르면 돌아오고 알림이 닫힌다", async () => {
  const p = await open(FLUTTER_RAW, "#/memo/2d7e9b10-0000-4a4a-8888-123456789abc");
  await press(button("휴지통"));
  await wait(20);
  const status = document.querySelector('[role="status"]');
  assert.match(status?.textContent ?? "", /휴지통으로 옮겼어요/);
  assert.match(text(), /메모 2개/);
  await press(button("되돌리기"));
  assert.match(text(), /메모 3개/);
  assert.equal(document.querySelector('[role="status"]')?.textContent, "");
  assert.deepEqual(p.memos(), JSON.parse(FLUTTER_RAW));
});

test("알림은 3초, 되돌리기가 있으면 5초 뒤 저절로 닫힌다", async (t) => {
  await open(FLUTTER_RAW, "#/trash");
  t.mock.timers.enable({ apis: ["setTimeout"] });
  const status = () => document.querySelector('[role="status"]')?.textContent ?? "";
  await press(button("되살리기"));
  assert.match(status(), /메모를 되살렸어요/);
  await act(async () => { t.mock.timers.tick(2900); });
  assert.match(status(), /메모를 되살렸어요/);
  await act(async () => { t.mock.timers.tick(200); });
  assert.equal(status(), "");
  await act(async () => { history.pushState({ inApp: true }, "", "#/memo/c0ffee00-1111-4222-8333-444455556666"); window.dispatchEvent(new HashChangeEvent("hashchange")); });
  await press(button("휴지통"));
  await act(async () => { t.mock.timers.tick(4900); });
  assert.match(status(), /휴지통으로 옮겼어요/);
  await act(async () => { t.mock.timers.tick(200); });
  assert.equal(status(), "");
});

test("지우기 확인 창: 이름·설명이 읽히고 「취소」에 커서, 취소·Esc 는 아무것도 안 지운다", async () => {
  const p = await open(FLUTTER_RAW, "#/trash");
  const steps = history.length;
  for (const close of [() => press(button("취소")), () => key("Escape")]) {
    button("지우기").focus();
    await press(button("지우기"));
    const box = dialog();
    assert.ok(box);
    assert.equal(box.getAttribute("aria-modal"), "true");
    assert.equal(document.getElementById(box.getAttribute("aria-labelledby") ?? "")?.textContent, "이 메모를 완전히 지울까요?");
    assert.equal(document.getElementById(box.getAttribute("aria-describedby") ?? "")?.textContent, "지운 메모는 되살릴 수 없어요.");
    assert.equal(document.activeElement, button("취소"));
    await close();
    await wait(20);
    assert.equal(dialog(), null);
    assert.equal(location.hash, "#/trash");
    assert.equal(document.activeElement, button("지우기"));
  }
  assert.equal(p.box.writes, 0);
  assert.ok(history.length <= steps + 1, "창을 여닫아도 기록이 쌓이지 않는다");
  await goBack();
  assert.match(text(), /메모 3개/);
});

test("확인 창 안에서 Tab 은 두 단추만 돈다", async () => {
  await open(FLUTTER_RAW, "#/trash");
  await press(button("휴지통 비우기"));
  const seen = [document.activeElement];
  for (let i = 0; i < 3; i += 1) { await key("Tab"); seen.push(document.activeElement); }
  assert.deepEqual(seen.map((el) => el?.textContent), ["취소", "비우기", "취소", "비우기"]);
});

test("확인 창이 떠 있을 때 뒤로 가기는 창만 닫고, 한 번 더 가면 목록", async () => {
  const p = await open(FLUTTER_RAW, "#/trash");
  await press(button("휴지통 비우기"));
  await goBack();
  assert.equal(dialog(), null);
  assert.equal(location.hash, "#/trash");
  assert.match(text(), /지난 메모/);
  assert.equal(p.box.writes, 0);
  await goBack();
  assert.match(text(), /메모 3개/);
});

test("「지우기」는 그 메모만, 「비우기」는 휴지통 전부만 지운다. 휴지통 밖 메모는 그대로", async () => {
  const list = JSON.parse(FLUTTER_RAW) as MemoRecord[];
  const raw = JSON.stringify([...list, { ...list[2], id: "t2", content: "둘째" }, { ...list[2], id: "t3", content: "셋째" }]);
  const p = await open(raw, "#/trash");
  await press(button("지우기"));
  await press(button("지우기", -1));
  await wait(20);
  assert.deepEqual(p.memos().map((m) => m.id), [...list.slice(0, 2).map((m) => m.id), list[3].id, "t2", "t3"]);
  await press(button("휴지통 비우기"));
  assert.match(dialog()?.textContent ?? "", /메모 2개를 완전히 지울까요\?/);
  await press(button("비우기"));
  await wait(20);
  assert.deepEqual(p.memos(), [list[0], list[1], list[3]]);
  assert.match(text(), /휴지통이 비어 있어요/);
  await goBack();
  assert.match(text(), /메모 3개/);
});

test("메모가 없으면 처음 화면, 휴지통에만 있으면 가는 길도 보인다", async () => {
  await open(null);
  assert.match(text(), /떠오른 생각,바로 적어 두세요/);
  assert.equal(buttons("휴지통 보기").length, 0);
  await act(async () => { root?.unmount(); });
  await open(JSON.stringify([(JSON.parse(FLUTTER_RAW) as MemoRecord[])[2]]));
  await press(button("휴지통 보기"));
  assert.match(text(), /지난 메모/);
});

test("읽지 못하면 화면을 멈추고, 「다시 불러오기」로 다시 읽는다", async () => {
  const p = await open(FLUTTER_RAW, "#/", (it) => { it.box.failGet = true; });
  assert.match(document.querySelector('[role="alert"]')?.textContent ?? "", /메모를 불러오지 못했어요/);
  assert.equal(buttons("새 메모 쓰기").length, 0);
  p.box.failGet = false;
  await press(button("다시 불러오기"));
  assert.match(text(), /메모 3개/);
});

test("없는 메모 주소로 열면 알려 주고 목록으로 보낸다", async () => {
  await open(FLUTTER_RAW, "#/memo/none");
  assert.match(text(), /이 메모를 찾지 못했어요/);
  await press(button("목록으로"));
  assert.match(text(), /메모 3개/);
});
