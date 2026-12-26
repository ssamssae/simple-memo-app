// 저장하기 전에, 새로 들어온 메모를 다음에 열 때 쓰는 검사기(parseMemoPayload)로 먼저 본다(T-261226-089).
// 검사기가 못 읽는 메모가 하나라도 저장되면 다음에 열 때 목록 전체가 멈춰 있던 메모까지 볼 수 없다.
import { formatDate, parseDate, type MemoRecord } from "./memo.ts";
import { parseMemoPayload } from "./origin-migration-core.js";

const DATE_KEYS = ["createdAt", "updatedAt", "deletedAt"] as const;

// 해가 먼저 오는 날짜만 읽는다: 2025/01/02 · 2025.1.2 · 2025-1-2 03:04. 01/02/2025 는 달과 날을 알 수 없어 읽지 않는다.
const LOOSE_DATE = /^\s*(\d{4})\s*[-./]\s*(\d{1,2})\s*[-./]\s*(\d{1,2})\.?(?:[T\s]\s*(\d{1,2}):(\d{2})(?::(\d{2})(?:\.(\d{1,6})\d*)?)?\s*(Z|z|[+-]\d{2}(?::?\d{2})?)?)?\s*$/;

/** 다른 꼴의 날짜를 앱이 쓰는 꼴로 바꾼다. 달력에 없는 날이거나 모르는 꼴이면 null. */
export function fixDate(value: unknown): string | null {
  const m = typeof value === "string" ? LOOSE_DATE.exec(value) : null;
  if (!m) return null;
  const [, y, mo, d, h = "0", mi = "00", s = "00", frac, tz = ""] = m;
  const day = new Date(Date.UTC(Number(y), Number(mo) - 1, Number(d)));
  if (day.getUTCMonth() !== Number(mo) - 1 || day.getUTCDate() !== Number(d)) return null;
  if (Number(h) > 23 || Number(mi) > 59 || Number(s) > 59) return null;
  const two = (part: string) => part.padStart(2, "0");
  const date = parseDate(`${y}-${two(mo)}-${two(d)}T${two(h)}:${mi}:${s}${frac ? `.${frac}` : ""}${tz}`);
  return date && formatDate(date);
}

const opens = (memo: MemoRecord): boolean => parseMemoPayload(JSON.stringify([memo])) !== null;

function readable(memo: MemoRecord): MemoRecord | null {
  if (opens(memo)) return memo;
  const fixed = { ...memo };
  for (const key of DATE_KEYS) {
    if (!parseDate(memo[key])) fixed[key] = fixDate(memo[key]) ?? memo[key];
  }
  return opens(fixed) ? fixed : null;
}

/** 새로 들어왔거나 바뀐 메모를 다시 읽을 수 있는 꼴로 맞춘 목록. 맞추지 못하는 메모가 하나라도 있으면 null. */
export function readableMemos(before: MemoRecord[], after: MemoRecord[]): MemoRecord[] | null {
  const known = new Set(before);
  const next: MemoRecord[] = [];
  for (const memo of after) {
    const kept = known.has(memo) ? memo : readable(memo);
    if (!kept) return null;
    next.push(kept);
  }
  return next;
}
