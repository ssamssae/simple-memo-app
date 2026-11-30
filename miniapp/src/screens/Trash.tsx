import { FixedBottomCTA, List, ListRow, Paragraph, TextButton, useDialog } from "@toss/tds-mobile";
import { colors } from "@toss/tds-colors";
import { BRAND_PRIMARY } from "../brand.ts";
import { dateLabel, deleteForever, emptyTrash, firstLine, restore, trashList, type MemoRecord } from "../memo.ts";
import { useMemos } from "../memos-context.tsx";

// 휴지통: 지운 메모는 비우기 전까지 남는다(자동으로 지우지 않는다 — 옛 판 4275c66 과 같다).
// 줄마다 「되살리기」「지우기」, 아래 「휴지통 비우기」. 완전히 지우는 두 단추는 한 번 더 묻는다.
export function TrashScreen({ memos }: { memos: MemoRecord[] }) {
  const { commit, notify } = useMemos();
  const { openConfirm } = useDialog();
  const items = trashList(memos);
  const now = new Date();

  const removeOne = async (memo: MemoRecord) => {
    const ok = await openConfirm({ title: "이 메모를 완전히 지울까요?", description: "지운 메모는 되살릴 수 없어요.", confirmButton: "지우기", cancelButton: "취소" });
    if (ok) commit((all) => deleteForever(all, memo.id));
  };
  const removeAll = async () => {
    const ok = await openConfirm({ title: `메모 ${items.length}개를 완전히 지울까요?`, description: "지운 메모는 되살릴 수 없어요.", confirmButton: "비우기", cancelButton: "취소" });
    if (ok) commit(emptyTrash);
  };

  return (
    <>
      <div className="list-top">
        <Paragraph typography="t3" fontWeight="bold" color={colors.grey900}>휴지통</Paragraph>
      </div>
      <Paragraph typography="t6" color={colors.grey600} className="trash-sub">비우기 전까지 남아 있어요.</Paragraph>
      {items.length === 0 ? (
        <div className="state-center">
          <Paragraph typography="t5" color={colors.grey600}>휴지통이 비어 있어요</Paragraph>
        </div>
      ) : (
        <List>
          {items.map((memo) => (
            <ListRow
              key={memo.id}
              contents={<ListRow.Texts type="2RowTypeA" top={firstLine(memo)} bottom={`${dateLabel(memo.deletedAt, now)} 지움`} />}
              right={
                <span className="trash-actions">
                  <TextButton size="small" color={colors.grey600} onClick={() => void removeOne(memo)}>지우기</TextButton>
                  <TextButton size="small" color={BRAND_PRIMARY} onClick={() => { commit((all) => restore(all, memo.id)); notify("메모를 되살렸어요"); }}>되살리기</TextButton>
                </span>
              }
            />
          ))}
        </List>
      )}
      {items.length > 0 ? <FixedBottomCTA color="dark" variant="weak" onClick={() => void removeAll()}>휴지통 비우기</FixedBottomCTA> : null}
    </>
  );
}
