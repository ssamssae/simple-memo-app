import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import type { MemoRecord } from "./memo.ts";
import { readableMemos } from "./readable.ts";
import { createSaver, loadMemos, saveMemos, type AsyncKV, type SyncKV } from "./store.ts";

export type MemosState =
  | { status: "loading" }
  | { status: "failed"; reason: string }
  | { status: "ready"; memos: MemoRecord[] };

// 화면 아래 알림 한 줄(되돌리기 단추가 붙을 수 있다). 앱 맨 위 Notices 가 띄운다 — 화면이 바뀌어도 사라지지 않게.
export type Notice = { id: number; text: string; undo?: () => void };

type MemosValue = {
  state: MemosState;
  // 목록을 바꾸고 저장한다. 저장까지 됐으면 true. 읽기 전·읽기 실패 때는 아무것도 안 한다(덮어쓰기 방지).
  // 다음에 열 때 읽지 못할 메모가 들어 있으면 목록도 저장 칸도 그대로 두고 알린 뒤 false 를 준다.
  commit: (change: (memos: MemoRecord[]) => MemoRecord[]) => Promise<boolean>;
  reload: () => void;
  notice: Notice | null;
  notify: (text: string, undo?: () => void) => void;
};

const MemosContext = createContext<MemosValue | null>(null);

export function useMemos(): MemosValue {
  const value = useContext(MemosContext);
  if (!value) throw new Error("MemosProvider 밖에서 useMemos 를 불렀다");
  return value;
}

export function MemosProvider({ native, local, blocked, children }: { native: AsyncKV | null; local: SyncKV | null; blocked: string | null; children: ReactNode }) {
  const [state, setState] = useState<MemosState>(blocked ? { status: "failed", reason: blocked } : { status: "loading" });
  const [notice, setNotice] = useState<Notice | null>(null);
  const current = useRef<MemoRecord[] | null>(null);
  const noticeId = useRef(0);

  const notify = useCallback((text: string, undo?: () => void) => {
    noticeId.current += 1;
    setNotice({ id: noticeId.current, text, undo });
  }, []);

  const save = useMemo(
    () => createSaver((memos) => saveMemos(native, local, memos), () => notify("저장하지 못했어요. 잠시 뒤 다시 적어 주세요.")),
    [native, local, notify],
  );

  const reload = useCallback(() => {
    if (blocked) return;
    setState({ status: "loading" });
    void loadMemos(native, local).then((result) => {
      if (result.ok) {
        current.current = result.memos;
        setState({ status: "ready", memos: result.memos });
      } else {
        current.current = null;
        setState({ status: "failed", reason: result.reason });
      }
    });
  }, [native, local, blocked]);

  useEffect(() => { reload(); }, [reload]);

  const commit = useCallback((change: (memos: MemoRecord[]) => MemoRecord[]) => {
    const before = current.current;
    if (!before) return Promise.resolve(false);
    const changed = change(before);
    if (changed === before) return Promise.resolve(true);
    const next = readableMemos(before, changed);
    if (!next) {
      // 부른 쪽이 이어서 「가져왔어요」를 띄워도 이 알림이 마지막에 남게 한 박자 뒤에 알린다.
      return Promise.resolve().then(() => {
        notify("읽을 수 없는 메모가 들어 있어 가져오지 않았어요. 있던 메모는 그대로예요.");
        return false;
      });
    }
    current.current = next;
    setState({ status: "ready", memos: next });
    return save(next);
  }, [save, notify]);

  const value = useMemo<MemosValue>(() => ({ state, commit, reload, notice, notify }), [state, commit, reload, notice, notify]);
  return <MemosContext.Provider value={value}>{children}</MemosContext.Provider>;
}
