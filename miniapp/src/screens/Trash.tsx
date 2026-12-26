import { useConfirm } from "../components/Confirm.tsx";
import { dateLabel, deleteForever, emptyTrash, firstLine, restore, trashList, type MemoRecord } from "../memo.ts";
import { useMemos } from "../memos-context.tsx";
import { useToday } from "../today.ts";

// 휴지통: 지운 메모는 비우기 전까지 남는다(자동으로 지우지 않는다 — 옛 판 4275c66 과 같다).
// 줄마다 「되살리기」「지우기」, 아래 「휴지통 비우기」. 완전히 지우는 두 단추는 한 번 더 묻는다.
export function TrashScreen({ memos }: { memos: MemoRecord[] }) {
  const { commit, notify } = useMemos();
  const { ask, dialog } = useConfirm();
  const items = trashList(memos);
  const today = useToday();

  const removeOne = async (memo: MemoRecord) => {
    const ok = await ask({ title: "이 메모를 완전히 지울까요?", description: "지운 메모는 되살릴 수 없어요.", confirm: "지우기" });
    if (ok) commit((all) => deleteForever(all, memo.id));
  };
  const removeAll = async () => {
    const ok = await ask({ title: `메모 ${items.length}개를 완전히 지울까요?`, description: "지운 메모는 되살릴 수 없어요.", confirm: "비우기" });
    if (ok) commit(emptyTrash);
  };

  return (
    <>
      <h1 className="title">휴지통</h1>
      <p className="lead">비우기 전까지 남아 있어요.</p>
      {items.length === 0 ? (
        <div className="state-center">
          <p className="lead">휴지통이 비어 있어요</p>
        </div>
      ) : (
        <ul className="rows trash-rows">
          {items.map((memo) => (
            <li key={memo.id} className="row">
              <div className="row-text">
                <span className="row-title">{firstLine(memo)}</span>
                <span className="row-sub">{dateLabel(memo.deletedAt, today)} 지움</span>
              </div>
              <div className="trash-actions">
                <button type="button" className="mb-link quiet" onClick={() => void removeOne(memo)}>지우기</button>
                <button type="button" className="mb-link" onClick={() => { commit((all) => restore(all, memo.id)); notify("메모를 되살렸어요"); }}>되살리기</button>
              </div>
            </li>
          ))}
        </ul>
      )}
      {items.length > 0 ? (
        <div className="bar">
          <button type="button" className="mb-btn mb-btn--secondary" onClick={() => void removeAll()}>휴지통 비우기</button>
        </div>
      ) : null}
      {dialog}
    </>
  );
}
