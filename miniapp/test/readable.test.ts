import assert from "node:assert/strict";
import test from "node:test";
import { formatDate, type MemoRecord } from "../src/memo.ts";
import { fixDate, readableMemos } from "../src/readable.ts";

test("해가 먼저 오는 다른 꼴의 날짜는 앱이 쓰는 꼴로 바꾼다", () => {
  for (const [value, fixed] of [
    ["2025/01/02", "2025-01-02T00:00:00.000"],
    ["2025.01.02", "2025-01-02T00:00:00.000"],
    ["2025. 1. 2.", "2025-01-02T00:00:00.000"],
    ["2025-1-2", "2025-01-02T00:00:00.000"],
    ["2025/01/02 3:04", "2025-01-02T03:04:00.000"],
    ["2025/01/02 03:04:05", "2025-01-02T03:04:05.000"],
    ["2025/01/02T03:04:05.1234567", "2025-01-02T03:04:05.123"],
    ["2024/02/29", "2024-02-29T00:00:00.000"],
    ["2025/01/02 03:04:05Z", formatDate(new Date(Date.UTC(2025, 0, 2, 3, 4, 5)))],
    ["2025/01/02 03:04:05 +09:00", formatDate(new Date(Date.UTC(2025, 0, 1, 18, 4, 5)))],
  ]) assert.equal(fixDate(value), fixed, value);
});

test("달력에 없는 날, 없는 시각, 달과 날을 알 수 없는 날짜는 짐작하지 않는다", () => {
  for (const value of ["2025/02/29", "2025/02/30", "2025/13/01", "2025/00/10", "2025/01/00", "2025/01/02 24:00", "2025/01/02 10:60", "01/02/2025", "25/01/02", "작년 여름", "", null, undefined, 1735776000000]) {
    assert.equal(fixDate(value), null, String(value));
  }
});

test("못 읽는 칸만 바꾸고, 있던 메모와 읽히는 칸과 모르는 칸은 그대로 둔다", () => {
  const old: MemoRecord = { id: "old", content: "있던 메모", createdAt: "2026-07-23T22:41:54.123456" };
  const added: MemoRecord = { id: "new", content: "글", createdAt: "2026-07-23T22:41:54.123456", updatedAt: "2025/01/02", deletedAt: "2025.1.3", doneAt: "2025/01/04", tag: [1] };
  const next = readableMemos([old], [old, added]);
  assert.equal(next?.[0], old);
  assert.deepEqual(next?.[1], { ...added, updatedAt: "2025-01-02T00:00:00.000", deletedAt: "2025-01-03T00:00:00.000" });
  assert.equal(added.updatedAt, "2025/01/02");
  assert.equal(readableMemos([old], [old, added, { id: "bad", updatedAt: "2025/02/30" }]), null);
});
