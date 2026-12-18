import assert from "node:assert/strict";
import test from "node:test";
import {
  activeCount, activeGroups, createMemo, dateLabel, deleteForever, emptyTrash, firstLine, formatDate, isTrashed,
  moveToTrash, parseDate, preview, restore, stampLabel, toggleFavorite, trashList, updateContent, type MemoRecord,
} from "../src/memo.ts";
import { FLUTTER_RAW } from "./fixtures.ts";

const memos = (): MemoRecord[] => JSON.parse(FLUTTER_RAW);

test("날짜: 다트 현지 시각(소수 3·6자리)·Z·+09:00 을 읽고, 이상한 글은 null", () => {
  assert.equal(parseDate("2026-07-23T22:41:54.123456")?.getTime(), new Date(2026, 6, 23, 22, 41, 54, 123).getTime());
  assert.equal(parseDate("2026-07-24T08:01:02.004")?.getTime(), new Date(2026, 6, 24, 8, 1, 2, 4).getTime());
  assert.equal(parseDate("2026-07-24T08:01:02Z")?.getTime(), Date.UTC(2026, 6, 24, 8, 1, 2));
  assert.equal(parseDate("2026-07-24T17:01:02+09:00")?.getTime(), Date.UTC(2026, 6, 24, 8, 1, 2));
  assert.equal(parseDate("2026-07-24")?.getTime(), new Date(2026, 6, 24).getTime());
  for (const bad of ["", "어제", "2026/07/24", null, undefined, 3]) assert.equal(parseDate(bad), null);
});

test("날짜 쓰기: 다트 toIso8601String 모양(현지·소수 3자리)이고 다시 읽으면 같은 시각", () => {
  const d = new Date(2026, 10, 30, 23, 42, 5, 120);
  assert.equal(formatDate(d), "2026-11-30T23:42:05.120");
  assert.equal(parseDate(formatDate(d))?.getTime(), d.getTime());
});

test("첫 줄 = 메모 이름(빈 줄 건너뜀, 없으면 「새 메모」), 나머지 = 미리보기", () => {
  const [a, , , empty] = memos();
  assert.equal(firstLine(a), "장보기");
  assert.equal(preview(a), "우유, 계란 두부");
  assert.equal(firstLine(empty), "새 메모");
  assert.equal(firstLine({ id: "x", content: "\n\n  둘째  \n" }), "둘째");
});

test("목록: 휴지통 빼고 즐겨찾기 먼저, 최근 고친 순 · 검색은 대소문자 무시", () => {
  const { favorites, others } = activeGroups(memos());
  assert.deepEqual(favorites.map((m) => m.content), ["읽을 책 목록"]);
  assert.deepEqual(others.map((m) => m.id), ["8f0c6a3e-1b2d-4c5e-9f00-aa11bb22cc33", "1690000000000"]);
  assert.equal(activeCount(memos()), 3);
  const found = activeGroups([...memos(), { id: "e", content: "Wifi 비번", updatedAt: "2026-01-01T00:00:00.000" }], "WIFI");
  assert.deepEqual(found.others.map((m) => m.id), ["e"]);
  assert.equal(activeGroups(memos(), "지난 메모").others.length, 0);   // 휴지통 메모는 검색에 안 나온다
});

test("고치기: 바꾼 메모의 내용·고친 시각만 바뀌고 모르는 칸·다른 메모는 그대로", () => {
  const before = memos();
  const now = new Date(2026, 11, 1, 9, 0, 0, 0);
  const after = updateContent(before, "2d7e9b10-0000-4a4a-8888-123456789abc", "읽을 책 목록\n아몬드", now);
  const changed = after[1];
  assert.equal(changed.content, "읽을 책 목록\n아몬드");
  assert.equal(changed.updatedAt, "2026-12-01T09:00:00.000");
  assert.deepEqual(changed.semanticEmbedding, [0.12, -0.5, 1]);
  assert.equal(changed.semanticEmbeddingModel, "m-1");
  assert.equal(changed.createdAt, before[1].createdAt);
  assert.equal(after[0], before[0]);
  assert.equal(after[2], before[2]);
  assert.equal(updateContent(before, before[0].id, before[0].content as string, now)[0], before[0]);   // 같은 글이면 안 바꾼다
});

test("새 메모는 맨 앞, 옛 판과 같은 칸", () => {
  const now = new Date(2026, 11, 1, 9, 0, 0, 0);
  const [fresh] = createMemo(memos(), "new-id", "첫 줄", now);
  assert.deepEqual(fresh, { id: "new-id", content: "첫 줄", isFavorite: false, createdAt: "2026-12-01T09:00:00.000", updatedAt: "2026-12-01T09:00:00.000" });
});

test("즐겨찾기는 고친 시각을 안 바꾼다", () => {
  const before = memos();
  const after = toggleFavorite(before, before[0].id);
  assert.equal(after[0].isFavorite, true);
  assert.equal(after[0].updatedAt, before[0].updatedAt);
});

test("휴지통: 옮기기·되살리기(deletedAt 칸 빠짐)·완전히 지우기는 휴지통 안만·비우기", () => {
  const now = new Date(2026, 11, 1, 9, 0, 0, 0);
  const before = memos();
  const trashed = moveToTrash(before, before[0].id, now);
  assert.equal(trashed[0].deletedAt, "2026-12-01T09:00:00.000");
  assert.deepEqual(trashList(trashed).map((m) => m.id), [before[0].id, before[2].id]);
  const back = restore(trashed, before[0].id);
  assert.equal("deletedAt" in back[0], false);
  assert.equal(JSON.stringify(back[0]), JSON.stringify(before[0]));
  assert.equal(deleteForever(before, before[0].id).length, 4);   // 휴지통 밖이면 안 지운다
  assert.equal(deleteForever(before, before[2].id).length, 3);
  assert.deepEqual(emptyTrash(before).map((m) => isTrashed(m)), [false, false, false]);
});

const groupCount = (rows: MemoRecord[], query: string): number => {
  const { favorites, others } = activeGroups(rows, query);
  return favorites.length + others.length;
};

test("검색: 풀어 쓴 한글(NFD)과 보통 한글(NFC)을 같은 낱말로 센다", () => {
  const nfc = "한글메모".normalize("NFC");
  const nfd = "한글메모".normalize("NFD");
  assert.equal(nfc.length, 4);
  assert.equal(nfd.length, 10);
  const storedNfd: MemoRecord[] = [{ id: "nfd", content: nfd }];
  const storedNfc: MemoRecord[] = [{ id: "nfc", content: nfc }];
  assert.equal(groupCount(storedNfd, nfc), 1);
  assert.equal(groupCount(storedNfc, nfd), 1);
  assert.equal(groupCount([{ id: "en", content: "Memo" }], "memo"), 1);
  assert.equal(groupCount(storedNfc, "없는낱말"), 0);
  assert.equal(storedNfd[0].content, nfd);
  assert.equal(activeGroups(storedNfd, nfc).others[0].content, nfd);
});

test("날짜 표시: 오늘·어제·올해·다른 해, 쓰기 화면 시각", () => {
  const now = new Date(2026, 11, 1, 9, 0);
  assert.equal(dateLabel("2026-12-01T00:10:00.000", now), "오늘");
  assert.equal(dateLabel("2026-11-30T23:59:00.000", now), "어제");
  assert.equal(dateLabel("2026-11-28T21:00:00.000", now), "11월 28일");
  assert.equal(dateLabel("2025-07-23T22:41:54.000", now), "2025년 7월 23일");
  assert.equal(dateLabel("이상함", now), "");
  assert.equal(stampLabel("2026-11-30T23:42:00.000"), "11월 30일 오후 11:42");
  assert.equal(stampLabel("2026-12-01T00:05:00.000"), "12월 1일 오전 12:05");
});
