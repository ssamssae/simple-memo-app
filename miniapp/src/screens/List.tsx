import { useState } from "react";
import { FixedBottomCTA, List, ListHeader, ListRow, Paragraph, SearchField, TextButton } from "@toss/tds-mobile";
import { colors } from "@toss/tds-colors";
import { BRAND_PRIMARY } from "../brand.ts";
import { activeCount, activeGroups, dateLabel, firstLine, preview, toggleFavorite, type MemoRecord } from "../memo.ts";
import { useMemos } from "../memos-context.tsx";
import { navigate } from "../route.ts";
import { Star } from "../components/Star.tsx";

// 목록(시안 1번): 「메모 N개」·휴지통 · 검색 칸 · 즐겨찾기/메모 묶음 · 아래 「새 메모 쓰기」.
// 메모가 하나도 없으면 처음 화면(시안 3번).
export function ListScreen({ memos }: { memos: MemoRecord[] }) {
  const { commit } = useMemos();
  const [query, setQuery] = useState("");
  const count = activeCount(memos);
  const now = new Date();

  if (count === 0 && query === "") return <EmptyScreen hasTrash={memos.length > 0} />;

  const { favorites, others } = activeGroups(memos, query);
  const row = (memo: MemoRecord) => {
    const sub = [dateLabel(memo.updatedAt, now), preview(memo)].filter((s) => s !== "").join(" · ");
    return (
      <ListRow
        key={memo.id}
        onClick={() => navigate({ name: "memo", id: memo.id })}
        contents={<ListRow.Texts type="2RowTypeA" top={firstLine(memo)} bottom={sub || " "} />}
        right={
          <button
            type="button"
            className="star-button"
            aria-label={memo.isFavorite ? "즐겨찾기 빼기" : "즐겨찾기"}
            aria-pressed={memo.isFavorite === true}
            onClick={(event) => { event.stopPropagation(); commit((all) => toggleFavorite(all, memo.id)); }}
          >
            <Star on={memo.isFavorite === true} />
          </button>
        }
      />
    );
  };

  return (
    <>
      <div className="list-top">
        <Paragraph typography="t3" fontWeight="bold" color={colors.grey900}>메모 {count}개</Paragraph>
        <TextButton size="medium" color={colors.grey600} onClick={() => navigate({ name: "trash" })}>휴지통</TextButton>
      </div>
      <div className="search-wrap">
        <SearchField placeholder="메모 검색" value={query} onChange={(e) => setQuery(e.target.value)} onDeleteClick={() => setQuery("")} aria-label="메모 검색" />
      </div>
      {favorites.length === 0 && others.length === 0 ? (
        <Paragraph typography="t6" color={colors.grey600} className="search-empty">「{query.trim()}」 들어간 메모가 없어요</Paragraph>
      ) : null}
      {favorites.length > 0 ? (
        <>
          <ListHeader title={<ListHeader.TitleParagraph typography="t7" fontWeight="medium" color={colors.grey600}>즐겨찾기</ListHeader.TitleParagraph>} />
          <List>{favorites.map(row)}</List>
        </>
      ) : null}
      {others.length > 0 ? (
        <>
          {favorites.length > 0 ? <ListHeader title={<ListHeader.TitleParagraph typography="t7" fontWeight="medium" color={colors.grey600}>메모</ListHeader.TitleParagraph>} /> : null}
          <List>{others.map(row)}</List>
        </>
      ) : null}
      <FixedBottomCTA onClick={() => navigate({ name: "new" })}>새 메모 쓰기</FixedBottomCTA>
    </>
  );
}

// 처음 화면(시안 3번): 큰 「메」 · 안내 두 줄 · 「첫 메모 쓰기」. 휴지통에만 메모가 있으면 휴지통 가는 글자 단추도 둔다.
function EmptyScreen({ hasTrash }: { hasTrash: boolean }) {
  return (
    <>
      <div className="empty">
        <div className="empty-badge" style={{ color: BRAND_PRIMARY }} aria-hidden="true">메</div>
        <Paragraph typography="t3" fontWeight="bold" color={colors.grey900} textAlign="center">떠오른 생각,<br />바로 적어 두세요</Paragraph>
        <Paragraph typography="t5" color={colors.grey700} textAlign="center" className="empty-sub">제목 없이 적어도 돼요.<br />첫 줄이 메모 이름이 돼요.</Paragraph>
        {hasTrash ? <TextButton size="medium" color={colors.grey600} onClick={() => navigate({ name: "trash" })}>휴지통 보기</TextButton> : null}
      </div>
      <FixedBottomCTA onClick={() => navigate({ name: "new" })}>첫 메모 쓰기</FixedBottomCTA>
    </>
  );
}
