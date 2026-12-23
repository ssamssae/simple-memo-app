import { useRef } from "react";

// 검색 칸. 글이 있으면 오른쪽에 지우기 단추가 나온다. 그림은 여기 그려 둔 것만 쓴다(인터넷 없이도 보인다).
export function SearchBox({ value, onChange }: { value: string; onChange: (value: string) => void }) {
  const input = useRef<HTMLInputElement>(null);
  return (
    <div className="search">
      <svg className="search-icon" width="20" height="20" viewBox="0 0 20 20" aria-hidden="true"><circle cx="9" cy="9" r="6" /><path d="M13.5 13.5L17 17" /></svg>
      <input
        ref={input}
        className="mb-input search-input"
        type="text"
        enterKeyHint="search"
        autoComplete="off"
        placeholder="메모 검색"
        aria-label="메모 검색"
        value={value}
        onChange={(event) => onChange(event.target.value)}
      />
      {value !== "" ? (
        <button type="button" className="search-clear" aria-label="검색어 지우기" onClick={() => { onChange(""); input.current?.focus(); }}>
          <svg width="20" height="20" viewBox="0 0 20 20" aria-hidden="true"><path d="M5 5l10 10M15 5L5 15" /></svg>
        </button>
      ) : null}
    </div>
  );
}
