import assert from "node:assert/strict";
import test from "node:test";
import { createSaver, loadMemos, saveMemos, type AsyncKV, type SyncKV } from "../src/store.ts";
import { parseMemoPayload } from "../src/origin-migration-core.js";
import { FLUTTER_RAW } from "./fixtures.ts";

function fakeNative(initial: Record<string, string> = {}, opts: { failGet?: boolean; failSet?: boolean } = {}) {
  const data = new Map(Object.entries(initial));
  const writes: Array<[string, string]> = [];
  const kv: AsyncKV = {
    getItem: async (k) => { if (opts.failGet) throw new Error("get"); return data.get(k) ?? null; },
    setItem: async (k, v) => { if (opts.failSet) throw new Error("set"); writes.push([k, v]); data.set(k, v); },
  };
  return { kv, data, writes };
}
function fakeLocal(initial: Record<string, string> = {}) {
  const data = new Map(Object.entries(initial));
  const kv: SyncKV = { getItem: (k) => data.get(k) ?? null, setItem: (k, v) => void data.set(k, v) };
  return { kv, data };
}

test("토스 저장소에 옛 판 메모가 있으면 그대로 읽고 쓰지 않는다", async () => {
  const n = fakeNative({ memos: FLUTTER_RAW });
  const r = await loadMemos(n.kv, fakeLocal().kv);
  assert.equal(r.ok, true);
  if (!r.ok) return;
  assert.equal(r.source, "native");
  assert.equal(r.memos.length, 4);
  assert.deepEqual(n.writes, []);
});

test("고치지 않고 다시 저장하면 글자가 옛 판 저장 글과 같다(칸 순서·모르는 칸 보존)", async () => {
  const n = fakeNative({ memos: FLUTTER_RAW });
  const r = await loadMemos(n.kv, null);
  assert.ok(r.ok);
  await saveMemos(n.kv, null, r.memos);
  assert.equal(n.data.get("memos"), FLUTTER_RAW);
});

test("토스 저장소 글이 깨졌으면 오류로 멈추고 아무것도 쓰지 않는다", async () => {
  for (const broken of ["{not json", "[{\"content\":\"id 없음\"}]", "\"그냥 글\""]) {
    const n = fakeNative({ memos: broken });
    const r = await loadMemos(n.kv, fakeLocal({ memos: FLUTTER_RAW }).kv);
    assert.deepEqual(r, { ok: false, reason: "native_broken" });
    assert.deepEqual(n.writes, []);
  }
});

test("토스 저장소 읽기가 실패하면 오류(빈 목록으로 보여 주지 않는다)", async () => {
  const r = await loadMemos(fakeNative({}, { failGet: true }).kv, fakeLocal({ memos: FLUTTER_RAW }).kv);
  assert.deepEqual(r, { ok: false, reason: "native_read_failed" });
});

test("토스 저장소가 비고 옛 플러터 웹 칸(flutter.memos, 두 번 싼 글)이 있으면 토스 저장소로 옮기고 옛 칸은 둔다", async () => {
  const n = fakeNative();
  const wrapped = JSON.stringify(FLUTTER_RAW);
  const l = fakeLocal({ "flutter.memos": wrapped });
  const r = await loadMemos(n.kv, l.kv);
  assert.ok(r.ok && r.source === "local" && r.memos.length === 4);
  assert.equal(n.writes.length, 1);
  assert.equal(n.data.get("memos"), FLUTTER_RAW);
  assert.equal(l.data.get("flutter.memos"), wrapped);
});

test("옮길 옛 칸이 깨졌으면 오류, 토스 저장소에 안 쓴다", async () => {
  const n = fakeNative();
  const r = await loadMemos(n.kv, fakeLocal({ memos: "깨짐" }).kv);
  assert.deepEqual(r, { ok: false, reason: "local_broken" });
  assert.deepEqual(n.writes, []);
});

test("옮겨 쓰기가 실패하면 오류", async () => {
  const r = await loadMemos(fakeNative({}, { failSet: true }).kv, fakeLocal({ memos: FLUTTER_RAW }).kv);
  assert.deepEqual(r, { ok: false, reason: "copy_failed" });
});

test("둘 다 비었으면 빈 목록", async () => {
  assert.deepEqual(await loadMemos(fakeNative().kv, fakeLocal().kv), { ok: true, memos: [], source: "empty" });
  assert.deepEqual(await loadMemos(fakeNative().kv, fakeLocal({ memos: "[]" }).kv), { ok: true, memos: [], source: "empty" });
});

test("토스 밖(개발 브라우저)은 localStorage 같은 칸을 읽고 쓴다", async () => {
  const l = fakeLocal({ memos: FLUTTER_RAW });
  const r = await loadMemos(null, l.kv);
  assert.ok(r.ok && r.source === "local");
  await saveMemos(null, l.kv, []);
  assert.equal(l.data.get("memos"), "[]");
});

test("저장한 글은 옛 판 검사기(parseMemoPayload)가 그대로 읽는다", async () => {
  const n = fakeNative();
  const list = JSON.parse(FLUTTER_RAW);
  await saveMemos(n.kv, null, list);
  assert.deepEqual(parseMemoPayload(n.data.get("memos")), list);
});

test("저장은 한 줄로: 앞 저장이 끝난 뒤 다음 저장, 실패는 알림", async () => {
  const order: string[] = [];
  let errors = 0;
  const slow = (ms: number) => new Promise((r) => setTimeout(r, ms));
  const save = createSaver(async (memos) => {
    const tag = String(memos.length);
    if (tag === "2") throw new Error("x");
    await slow(tag === "1" ? 30 : 0);
    order.push(tag);
  }, () => { errors += 1; });
  await Promise.all([save([{ id: "a" }]), save([{ id: "a" }, { id: "b" }]), save([])]);
  assert.deepEqual(order, ["1", "0"]);
  assert.equal(errors, 1);
});
