import "./dom-setup.ts";
import assert from "node:assert/strict";
import { afterEach, test } from "node:test";
import { act } from "react";
import { createRoot, type Root } from "react-dom/client";
import App from "../src/App.tsx";
import { MemosProvider, useMemos } from "../src/memos-context.tsx";
import type { MemoRecord } from "../src/memo.ts";
import type { AsyncKV } from "../src/store.ts";
import { FLUTTER_RAW } from "./fixtures.ts";

// 듬뿍의 「백업 가져오기」(app-in-minusbeta scripts/overlays/memoyo/host-actions.tsx)가 하는 그대로 넣고, 껐다가 다시 연다(T-261226-089).

let root: Root | null = null;
let memos: ReturnType<typeof useMemos> | null = null;

function Hold() {
  memos = useMemos();
  return null;
}

function phone(raw: string | null) {
  const box = { raw, writes: 0 };
  const native: AsyncKV = {
    getItem: async () => box.raw,
    setItem: async (_key, value) => { box.raw = value; box.writes += 1; },
  };
  return { box, native, saved: () => JSON.parse(box.raw ?? "[]") as MemoRecord[] };
}

async function close() {
  await act(async () => { root?.unmount(); });
  root = null;
  document.body.innerHTML = "";
}

async function open(native: AsyncKV) {
  await close();
  history.replaceState(null, "", "#/");
  root = createRoot(document.body.appendChild(document.createElement("div")));
  await act(async () => { root?.render(<MemosProvider native={native} local={null} blocked={null}><App /><Hold /></MemosProvider>); });
}

async function bring(added: Array<Record<string, unknown>>) {
  await act(async () => {
    assert.ok(memos);
    void memos.commit((all) => [...all, ...(added as MemoRecord[])]);
    memos.notify(`${added.length}개를 가져왔어요.`);
  });
}

afterEach(close);

const text = () => (document.body.textContent ?? "").replace(/\s+/g, " ");
const toast = () => document.querySelector('[role="status"]')?.textContent ?? "";

test("날짜가 2025/01/02 꼴인 백업을 가져와도 다시 열린다", async () => {
  const p = phone(FLUTTER_RAW);
  await open(p.native);
  await bring([{ id: "slash", content: "옛 메모", isFavorite: false, createdAt: "2025/01/02", updatedAt: "2025/01/02" }]);
  assert.match(toast(), /1개를 가져왔어요/);
  assert.match(text(), /메모 4개/);

  await open(p.native);
  assert.doesNotMatch(text(), /저장된 메모를 읽지 못했어요/);
  assert.match(text(), /메모 4개/);
  assert.match(text(), /2025년 1월 2일/);
  assert.deepEqual(p.saved().slice(0, 4), JSON.parse(FLUTTER_RAW));
  assert.equal(p.saved()[4].createdAt, "2025-01-02T00:00:00.000");
});

test("읽을 수 있게 바꾸지 못하는 메모가 하나라도 있으면 아무것도 넣지 않고 알린다. 있던 메모는 글자 하나 바뀌지 않는다", async () => {
  const good = { id: "good", content: "멀쩡한 메모", createdAt: "2025-01-02T03:04:05.000", updatedAt: "2025-01-02T03:04:05.000" };
  for (const bad of [
    { id: "bad", content: "날짜가 글", createdAt: "작년 여름", updatedAt: "작년 여름" },
    { id: "bad", content: "없는 날", createdAt: "2025/02/30", updatedAt: "2025/02/30" },
    { id: "bad", content: "달과 날을 알 수 없음", createdAt: "01/02/2025", updatedAt: "01/02/2025" },
    { id: 7, content: "숫자 이름표", createdAt: good.createdAt, updatedAt: good.updatedAt },
  ]) {
    const p = phone(FLUTTER_RAW);
    await open(p.native);
    await bring([good, bad]);
    assert.match(toast(), /가져오지 않았어요/, bad.content);
    assert.doesNotMatch(toast(), /개를 가져왔어요/, bad.content);
    assert.match(text(), /메모 3개/, bad.content);
    assert.equal(p.box.writes, 0, bad.content);
    assert.equal(p.box.raw, FLUTTER_RAW, bad.content);

    await open(p.native);
    assert.match(text(), /메모 3개/, bad.content);
  }
});

test("앱이 읽는 날짜는 글자 그대로 둔다", async () => {
  const p = phone(null);
  await open(p.native);
  const rows = (JSON.parse(FLUTTER_RAW) as MemoRecord[]).concat({ id: "z", content: "표준시", createdAt: "2026-07-24T08:01:02Z", updatedAt: "2026-07-24T17:01:02+09:00" });
  await bring(rows);
  assert.equal(p.box.raw, JSON.stringify(rows));
});
