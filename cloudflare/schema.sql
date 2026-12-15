-- 메모 1개 = 앱 Memo.toJson() 객체를 json 칸에 그대로 둔다.
-- updated_at 은 그 객체의 updatedAt 글자다. 시각 크기로 비교하지 않는다.
CREATE TABLE memos (
  id TEXT PRIMARY KEY,
  json TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  deleted_at TEXT,
  sort_index REAL NOT NULL
);
