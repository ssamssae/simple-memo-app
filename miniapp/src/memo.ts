// 메모 한 개의 모양과 목록 계산(화면·저장과 떨어진 순수 함수).
// 저장 모양은 옛 플러터 메모요(lib/models/memo.dart Memo.toJson)와 같다 — 같은 저장 칸(memos)을 옛 판과 새 판이 같이 읽는다.
// 모르는 칸(semanticEmbedding 등)은 지우지 않고 그대로 둔다. 바꾸는 칸만 바꾼다.

export type MemoRecord = {
  id: string;
  content?: string | null;
  isFavorite?: boolean | null;
  createdAt?: string | null;
  updatedAt?: string | null;
  deletedAt?: string | null;
  [key: string]: unknown;
};

export const STORAGE_KEY = "memos";
export const NEW_MEMO_TITLE = "새 메모";

// 날짜 글자 → Date. 다트 toIso8601String 모양(시간대 없음 = 폰 현지 시각, 소수 초 1~6자리)과 Z·+09:00 모양을 읽는다.
// Date.parse 는 기기마다 소수 초 6자리 처리가 달라서 직접 읽는다. 못 읽으면 null.
const DATE_RE = /^(\d{4})-(\d{2})-(\d{2})(?:[T ](\d{2}):(\d{2})(?::(\d{2})(?:\.(\d{1,6}))?)?)?(Z|z|[+-]\d{2}(?::?\d{2})?)?$/;

export function parseDate(value: unknown): Date | null {
  if (typeof value !== "string") return null;
  const m = DATE_RE.exec(value);
  if (!m) return null;
  const [, y, mo, d, h = "0", mi = "0", s = "0", frac = "", tz] = m;
  const ms = frac ? Math.floor(Number((frac + "000000").slice(0, 6)) / 1000) : 0;
  const parts = [Number(y), Number(mo) - 1, Number(d), Number(h), Number(mi), Number(s), ms] as const;
  let date: Date;
  if (tz) {
    let offsetMin = 0;
    if (tz !== "Z" && tz !== "z") {
      const sign = tz[0] === "-" ? -1 : 1;
      const digits = tz.slice(1).replace(":", "");
      offsetMin = sign * (Number(digits.slice(0, 2)) * 60 + Number(digits.slice(2, 4) || "0"));
    }
    date = new Date(Date.UTC(...parts) - offsetMin * 60_000);
  } else {
    date = new Date(...parts);
  }
  return Number.isNaN(date.getTime()) ? null : date;
}

// Date → 다트 toIso8601String 과 같은 현지 시각 모양(예 2026-11-30T23:42:05.120). 옛 판이 다시 읽을 수 있게 같은 모양으로 쓴다.
export function formatDate(date: Date): string {
  const p = (n: number, w = 2) => String(n).padStart(w, "0");
  return `${p(date.getFullYear(), 4)}-${p(date.getMonth() + 1)}-${p(date.getDate())}T${p(date.getHours())}:${p(date.getMinutes())}:${p(date.getSeconds())}.${p(date.getMilliseconds(), 3)}`;
}

const lines = (content: unknown): string[] =>
  (typeof content === "string" ? content : "").split("\n").map((l) => l.trim()).filter((l) => l.length > 0);

// 첫 줄 = 메모 이름(옛 판 Memo.firstLine 과 같다 — 빈 줄은 건너뛰고, 없으면 「새 메모」).
export function firstLine(memo: MemoRecord): string {
  return lines(memo.content)[0] ?? NEW_MEMO_TITLE;
}

// 둘째 줄부터 = 목록 아래 줄 미리보기.
export function preview(memo: MemoRecord): string {
  return lines(memo.content).slice(1).join(" ");
}

export const isTrashed = (memo: MemoRecord): boolean => memo.deletedAt != null && memo.deletedAt !== "";
const time = (value: unknown): number => parseDate(value)?.getTime() ?? 0;

// 목록 날짜: 오늘 · 어제 · 올해 M월 D일 · 그 전 YYYY년 M월 D일.
export function dateLabel(value: unknown, now: Date): string {
  const date = parseDate(value);
  if (!date) return "";
  const day = (d: Date) => new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();
  const diff = Math.round((day(now) - day(date)) / 86_400_000);
  if (diff === 0) return "오늘";
  if (diff === 1) return "어제";
  const md = `${date.getMonth() + 1}월 ${date.getDate()}일`;
  return date.getFullYear() === now.getFullYear() ? md : `${date.getFullYear()}년 ${md}`;
}

// 쓰기 화면 머리 시각: 11월 30일 오후 11:42
export function stampLabel(value: unknown): string {
  const date = parseDate(value);
  if (!date) return "";
  const h = date.getHours();
  const half = h < 12 ? "오전" : "오후";
  const h12 = h % 12 === 0 ? 12 : h % 12;
  return `${date.getMonth() + 1}월 ${date.getDate()}일 ${half} ${h12}:${String(date.getMinutes()).padStart(2, "0")}`;
}

// 휴지통 밖 메모: 즐겨찾기 먼저, 각 묶음은 최근 고친 순.
export function activeGroups(memos: MemoRecord[], query = ""): { favorites: MemoRecord[]; others: MemoRecord[] } {
  // 견줄 때만 NFC로 맞춘다. 맥에서 붙여 넣은 풀어 쓴 한글(NFD)도 보통 자판(NFC) 낱말로 찾게 하고, 저장된 글은 그대로 둔다.
  const fold = (value: string) => value.normalize("NFC").toLowerCase();
  const q = fold(query.trim());
  const active = memos
    .filter((m) => !isTrashed(m))
    .filter((m) => q === "" || (typeof m.content === "string" && fold(m.content).includes(q)))
    .sort((a, b) => time(b.updatedAt) - time(a.updatedAt));
  return { favorites: active.filter((m) => m.isFavorite === true), others: active.filter((m) => m.isFavorite !== true) };
}

export const activeCount = (memos: MemoRecord[]): number => memos.filter((m) => !isTrashed(m)).length;

// 휴지통: 최근 지운 순.
export function trashList(memos: MemoRecord[]): MemoRecord[] {
  return memos.filter(isTrashed).sort((a, b) => time(b.deletedAt) - time(a.deletedAt));
}

export const findMemo = (memos: MemoRecord[], id: string): MemoRecord | undefined => memos.find((m) => m.id === id);

// 새 id — 옛 판(uuid v4)과 같은 모양.
export function newId(random: () => string = () => crypto.randomUUID()): string {
  return random();
}

const touch = (memos: MemoRecord[], id: string, change: (m: MemoRecord) => MemoRecord): MemoRecord[] =>
  memos.map((m) => (m.id === id ? change(m) : m));

export function createMemo(memos: MemoRecord[], id: string, content: string, now: Date): MemoRecord[] {
  const stamp = formatDate(now);
  return [{ id, content, isFavorite: false, createdAt: stamp, updatedAt: stamp }, ...memos];
}

export function updateContent(memos: MemoRecord[], id: string, content: string, now: Date): MemoRecord[] {
  return touch(memos, id, (m) => (m.content === content ? m : { ...m, content, updatedAt: formatDate(now) }));
}

// 즐겨찾기는 고친 시각을 바꾸지 않는다(옛 판과 같다).
export function toggleFavorite(memos: MemoRecord[], id: string): MemoRecord[] {
  return touch(memos, id, (m) => ({ ...m, isFavorite: m.isFavorite !== true }));
}

export function moveToTrash(memos: MemoRecord[], id: string, now: Date): MemoRecord[] {
  return touch(memos, id, (m) => ({ ...m, deletedAt: formatDate(now) }));
}

// 되살리기 = deletedAt 칸을 뺀다(옛 판 toJson 은 null 이면 칸을 안 쓴다).
export function restore(memos: MemoRecord[], id: string): MemoRecord[] {
  return touch(memos, id, (m) => {
    const { deletedAt: _gone, ...rest } = m;
    return rest as MemoRecord;
  });
}

// 완전히 지우기는 휴지통 안 메모만. 휴지통 밖 메모는 그대로.
export function deleteForever(memos: MemoRecord[], id: string): MemoRecord[] {
  return memos.filter((m) => !(m.id === id && isTrashed(m)));
}

export function emptyTrash(memos: MemoRecord[]): MemoRecord[] {
  return memos.filter((m) => !isTrashed(m));
}
