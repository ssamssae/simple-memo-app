import { useEffect, useRef, useState } from "react";
import { Button, FixedBottomCTA, Paragraph } from "@toss/tds-mobile";
import { colors } from "@toss/tds-colors";
import { BRAND_PRIMARY } from "../brand.ts";
import { createMemo, findMemo, isTrashed, moveToTrash, newId, restore, stampLabel, updateContent, type MemoRecord } from "../memo.ts";
import { useMemos } from "../memos-context.tsx";
import { back, navigate } from "../route.ts";

const SAVE_DELAY_MS = 400;

// 쓰기(시안 2번): 머리 시각·「저장됨」 · 큰 글 칸 · 아래 「휴지통」「다 썼어요」.
// 적는 대로 저장한다(멈춘 뒤 0.4초, 화면을 떠날 때 바로). 새 메모는 첫 글자를 적을 때 만든다 — 빈 새 메모는 남기지 않는다.
export function EditScreen({ memos, id }: { memos: MemoRecord[]; id: string | null }) {
  const { commit, notify } = useMemos();
  const existing = id ? findMemo(memos, id) : undefined;
  const [text, setText] = useState(() => (typeof existing?.content === "string" ? existing.content : ""));
  const [saved, setSaved] = useState(false);
  const memoId = useRef<string | null>(existing ? existing.id : null);
  const pending = useRef<string | null>(null);
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null);
  const area = useRef<HTMLTextAreaElement>(null);

  // 지금 글을 목록에 넣는다. 새 메모면 처음 한 번 만든다. 주소(#/new)는 그대로 둔다 — 바꾸면 화면이 새로 그려져 키보드가 닫힌다.
  const flush = () => {
    if (timer.current) { clearTimeout(timer.current); timer.current = null; }
    const value = pending.current;
    pending.current = null;
    if (value === null) return;
    if (memoId.current === null) {
      if (value.trim() === "") return;
      const fresh = newId();
      memoId.current = fresh;
      commit((all) => createMemo(all, fresh, value, new Date()));
    } else {
      const target = memoId.current;
      commit((all) => updateContent(all, target, value, new Date()));
    }
    setSaved(true);
  };
  const flushRef = useRef(flush);
  flushRef.current = flush;

  // 화면을 떠날 때·앱이 가려질 때 남은 글을 바로 저장한다.
  useEffect(() => {
    const onHide = () => { if (document.visibilityState === "hidden") flushRef.current(); };
    document.addEventListener("visibilitychange", onHide);
    return () => {
      document.removeEventListener("visibilitychange", onHide);
      flushRef.current();
    };
  }, []);

  // 새 메모는 열자마자 글 칸에 커서를 둔다.
  useEffect(() => { if (!existing) area.current?.focus(); }, []); // eslint-disable-line react-hooks/exhaustive-deps

  if (id && !existing) {
    return (
      <div className="state-center">
        <Paragraph typography="t5" color={colors.grey700}>이 메모를 찾지 못했어요.</Paragraph>
        <Button size="medium" variant="weak" onClick={() => navigate({ name: "list" }, { replace: true })}>목록으로</Button>
      </div>
    );
  }

  const onChange = (value: string) => {
    setText(value);
    setSaved(false);
    pending.current = value;
    if (timer.current) clearTimeout(timer.current);
    timer.current = setTimeout(() => flushRef.current(), SAVE_DELAY_MS);
  };

  const current = memoId.current ? findMemo(memos, memoId.current) : undefined;
  const stamp = stampLabel(current?.updatedAt ?? null);
  const trashed = current ? isTrashed(current) : false;

  const toTrash = () => {
    flush();
    const target = memoId.current;
    if (target === null) { back(); return; }
    commit((all) => moveToTrash(all, target, new Date()));
    notify("휴지통으로 옮겼어요", () => commit((all) => restore(all, target)));
    back();
  };

  return (
    <>
      <div className="edit-meta">
        <Paragraph typography="t7" color={colors.grey500} fontWeight="semibold">
          {stamp || "새 메모"}
          {saved && current ? <span className="edit-saved" style={{ color: BRAND_PRIMARY }}>✓ 저장됨</span> : null}
          {trashed ? <span className="edit-saved">· 휴지통에 있는 메모</span> : null}
        </Paragraph>
      </div>
      <textarea
        ref={area}
        className="edit-area"
        value={text}
        onChange={(e) => onChange(e.target.value)}
        onBlur={() => flush()}
        placeholder="떠오른 생각을 적어 보세요"
        aria-label="메모 내용"
      />
      <FixedBottomCTA.Double
        leftButton={<Button variant="weak" color="dark" onClick={toTrash} disabled={memoId.current === null && text.trim() === ""}>휴지통</Button>}
        rightButton={<Button onClick={() => { flush(); back(); }}>다 썼어요</Button>}
      />
    </>
  );
}
