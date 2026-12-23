// 메모 읽기·쓰기. 저장 칸 = 토스 앱 저장소(Storage)의 "memos" — 옛 플러터 판(lib/ait/ait_memo_store.dart)이 쓰던 칸과 같고 모양도 같다(JSON 배열 글자).
// 토스 밖(개발 브라우저)에서는 이 앱 localStorage 의 같은 칸을 쓴다.
//
// 메모를 잃지 않는 규칙:
// 1) 저장소에서 읽은 글을 못 알아보면(깨짐) 오류로 멈춘다 — 빈 목록으로 보여 주고 덮어쓰지 않는다.
// 2) 토스 저장소가 비어 있으면 이 앱 localStorage 의 옛 칸("memos", 플러터 웹 "flutter.memos")을 찾아 토스 저장소로 옮겨 쓴다. 옛 칸은 지우지 않는다.
// 3) 읽기에 실패한 동안에는 쓰지 않는다(화면이 쓰기 단추를 막는다).
import { parseMemoPayload } from "./origin-migration-core.js";
import { STORAGE_KEY, type MemoRecord } from "./memo.ts";

export interface AsyncKV {
  getItem(key: string): Promise<string | null | undefined>;
  setItem(key: string, value: string): Promise<void>;
}
export interface SyncKV {
  getItem(key: string): string | null;
  setItem(key: string, value: string): void;
}

// 옛 칸 이름: 플러터 웹 shared_preferences 는 "flutter." 를 붙여 localStorage 에 둔다(값은 JSON 글자를 한 번 더 JSON 으로 싼 모양 — parseMemoPayload 가 둘 다 읽는다).
export const LOCAL_FALLBACK_KEYS = [STORAGE_KEY, "flutter.memos"] as const;

export type LoadResult =
  | { ok: true; memos: MemoRecord[]; source: "native" | "local" | "empty" }
  | { ok: false; reason: "native_read_failed" | "native_broken" | "local_broken" | "copy_failed" };

const asList = (raw: string): MemoRecord[] | null => parseMemoPayload(raw) as MemoRecord[] | null;

function readLocal(local: SyncKV | null): { found: false } | { found: true; memos: MemoRecord[] | null } {
  if (!local) return { found: false };
  for (const key of LOCAL_FALLBACK_KEYS) {
    let raw: string | null = null;
    try { raw = local.getItem(key); } catch { raw = null; }
    if (raw === null || raw === "") continue;
    return { found: true, memos: asList(raw) };
  }
  return { found: false };
}

export async function loadMemos(native: AsyncKV | null, local: SyncKV | null): Promise<LoadResult> {
  if (native) {
    let raw: string | null | undefined;
    try { raw = await native.getItem(STORAGE_KEY); } catch { return { ok: false, reason: "native_read_failed" }; }
    if (raw != null && raw !== "") {
      const memos = asList(raw);
      return memos ? { ok: true, memos, source: "native" } : { ok: false, reason: "native_broken" };
    }
    const old = readLocal(local);
    if (!old.found) return { ok: true, memos: [], source: "empty" };
    if (!old.memos) return { ok: false, reason: "local_broken" };
    if (old.memos.length === 0) return { ok: true, memos: [], source: "empty" };
    try { await native.setItem(STORAGE_KEY, JSON.stringify(old.memos)); } catch { return { ok: false, reason: "copy_failed" }; }
    return { ok: true, memos: old.memos, source: "local" };
  }
  const old = readLocal(local);
  if (!old.found) return { ok: true, memos: [], source: "empty" };
  return old.memos ? { ok: true, memos: old.memos, source: "local" } : { ok: false, reason: "local_broken" };
}

export async function saveMemos(native: AsyncKV | null, local: SyncKV | null, memos: MemoRecord[]): Promise<void> {
  const raw = JSON.stringify(memos);
  if (native) return native.setItem(STORAGE_KEY, raw);
  if (!local) throw new Error("no_storage");
  local.setItem(STORAGE_KEY, raw);
}

// 저장을 한 줄로 세운다 — 앞 저장이 끝난 뒤 다음 저장을 한다(늦게 끝난 옛 목록이 새 목록을 덮지 않게). 실패는 onError 로 알리고 false 를 준다.
export function createSaver(save: (memos: MemoRecord[]) => Promise<void>, onError: () => void): (memos: MemoRecord[]) => Promise<boolean> {
  let chain: Promise<boolean> = Promise.resolve(true);
  return (memos) => {
    chain = chain.then(() => save(memos)).then(() => true, () => { onError(); return false; });
    return chain;
  };
}
