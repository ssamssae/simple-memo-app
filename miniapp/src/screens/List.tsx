import { useState } from "react";
import { SearchBox } from "../components/SearchBox.tsx";
import { Star } from "../components/Star.tsx";
import { HostActions } from "../host-actions.tsx";
import { activeCount, activeGroups, dateLabel, firstLine, preview, toggleFavorite, type MemoRecord } from "../memo.ts";
import { useMemos } from "../memos-context.tsx";
import { navigate } from "../route.ts";
import { useToday } from "../today.ts";

// 목록(시안 1번): 「메모 N개」·휴지통 · 검색 칸 · 즐겨찾기/메모 묶음 · 아래 「새 메모 쓰기」.
// 메모가 하나도 없으면 처음 화면(시안 3번).
export function ListScreen({ memos }: { memos: MemoRecord[] }) {
  const { commit } = useMemos();
  const [query, setQuery] = useState("");
  const count = activeCount(memos);
  const today = useToday();

  if (count === 0 && query === "") return <EmptyScreen hasTrash={memos.length > 0} />;

  const { favorites, others } = activeGroups(memos, query);
  const row = (memo: MemoRecord) => {
    const sub = [dateLabel(memo.updatedAt, today), preview(memo)].filter((s) => s !== "").join(" · ");
    return (
      <li key={memo.id} className="row">
        <button type="button" className="row-open" onClick={() => navigate({ name: "memo", id: memo.id })}>
          <span className="row-title">{firstLine(memo)}</span>
          {sub ? <span className="row-sub">{sub}</span> : null}
        </button>
        <button
          type="button"
          className="star-button"
          aria-label={memo.isFavorite ? "즐겨찾기 빼기" : "즐겨찾기"}
          aria-pressed={memo.isFavorite === true}
          onClick={() => commit((all) => toggleFavorite(all, memo.id))}
        >
          <Star on={memo.isFavorite === true} />
        </button>
      </li>
    );
  };

  return (
    <>
      <div className="list-top">
        <h1 className="title">메모 {count}개</h1>
        <div className="list-actions">
          <HostActions />
          <button type="button" className="mb-link quiet" onClick={() => navigate({ name: "trash" })}>휴지통</button>
        </div>
      </div>
      <SearchBox value={query} onChange={setQuery} />
      {favorites.length === 0 && others.length === 0 ? <p className="lead search-empty">「{query.trim()}」 들어간 메모가 없어요</p> : null}
      {favorites.length > 0 ? (
        <>
          <h2 className="group-title">즐겨찾기</h2>
          <ul className="rows">{favorites.map(row)}</ul>
        </>
      ) : null}
      {others.length > 0 ? (
        <>
          {favorites.length > 0 ? <h2 className="group-title">메모</h2> : null}
          <ul className="rows">{others.map(row)}</ul>
        </>
      ) : null}
      <div className="bar">
        <button type="button" className="mb-btn mb-btn--primary" onClick={() => navigate({ name: "new" })}>새 메모 쓰기</button>
      </div>
    </>
  );
}

// 처음 화면(시안 3번): 큰 「메」 · 안내 두 줄 · 「첫 메모 쓰기」. 휴지통에만 메모가 있으면 휴지통 가는 글자 단추도 둔다.
function EmptyScreen({ hasTrash }: { hasTrash: boolean }) {
  return (
    <>
      <div className="empty">
        <div className="empty-badge" aria-hidden="true">메</div>
        <h1 className="title">떠오른 생각,<br />바로 적어 두세요</h1>
        <p className="lead">제목 없이 적어도 돼요.<br />첫 줄이 메모 이름이 돼요.</p>
        <div className="list-actions">
          <HostActions />
          {hasTrash ? <button type="button" className="mb-link quiet" onClick={() => navigate({ name: "trash" })}>휴지통 보기</button> : null}
        </div>
      </div>
      <div className="bar">
        <button type="button" className="mb-btn mb-btn--primary" onClick={() => navigate({ name: "new" })}>첫 메모 쓰기</button>
      </div>
    </>
  );
}
