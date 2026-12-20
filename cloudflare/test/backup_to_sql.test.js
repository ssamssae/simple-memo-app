import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { listMemos, MAX_MEMO_JSON } from '../lib/memos.js';
import { createDb, memo, withClient } from '../testing/client.js';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const tool = join(root, 'tools/backup_to_sql.mjs');
const schema = readFileSync(join(root, 'schema.sql'), 'utf8');

function statementApi(statement, params) {
  return {
    bind(...next) {
      return statementApi(statement, next);
    },
    async run() {
      const info = statement.run(...params);
      return { success: true, meta: { changes: Number(info.changes) } };
    },
    async all() {
      return { results: statement.all(...params) };
    },
    async first() {
      return statement.get(...params) ?? null;
    },
  };
}

function wrapDb(db) {
  return {
    prepare(sql) {
      return statementApi(db.prepare(sql), []);
    },
  };
}

function tempDir() {
  return mkdtempSync(join(tmpdir(), 'backup-to-sql-'));
}

function fakeMemo(over = {}) {
  return memo(over);
}

function runTool(memos, dir = tempDir()) {
  const input = join(dir, 'memos.json');
  const output = join(dir, 'out.sql');
  writeFileSync(input, JSON.stringify(memos), 'utf8');
  const ran = spawnSync(process.execPath, [tool, input, output], {
    encoding: 'utf8',
  });
  return { ran, input, output, dir };
}

function applySql(sqlText) {
  const db = new DatabaseSync(':memory:');
  db.exec(schema);
  if (sqlText.trim() !== '') db.exec(sqlText);
  return db;
}

async function listed(db) {
  const response = await listMemos({ env: { DB: wrapDb(db) } });
  assert.equal(response.status, 200);
  return response.json();
}

function assertNoMemoText(text, memos) {
  for (const item of memos) {
    if (item && typeof item.content === 'string' && item.content.length > 0) {
      assert.equal(text.includes(item.content), false);
    }
    if (item && typeof item.id === 'string' && item.id.length > 2) {
      assert.equal(text.includes(item.id), false);
    }
  }
}

test('도구가 가짜 백업을 SQL 로 바꾸고 개수만 찍는다', () => {
  const memos = [
    fakeMemo({ id: 'keep-1', content: '비밀글하나' }),
    { id: 'skip-1', content: '필수빠짐' },
  ];
  const { ran, output } = runTool(memos);
  assert.equal(ran.status, 0, ran.stderr);
  assert.match(ran.stdout, /^넣을 1 · 건너뜀 1 · 사진 이름 가진 메모 0\n$/);
  assertNoMemoText(`${ran.stdout}${ran.stderr}`, memos);
  const sql = readFileSync(output, 'utf8');
  assert.match(sql, /INSERT OR IGNORE INTO memos/);
  assert.equal(sql.includes('비밀글하나'), true);
});

test('작은따옴표·줄바꿈·이모지·한글 메모를 넣고 서버 목록이 같은 메모·같은 순서를 돌려준다', async () => {
  const memos = [
    fakeMemo({
      id: 'quote-1',
      content: "그건 '내' 메모야\n둘째 줄 📝 한글",
    }),
    fakeMemo({
      id: 'photo-1',
      content: '사진 이름만',
      images: ['pic.jpg'],
    }),
    fakeMemo({
      id: 'plain-1',
      content: '보통 글',
      customNote: { keep: true },
    }),
  ];
  const { ran, output } = runTool(memos);
  assert.equal(ran.status, 0, ran.stderr);
  assert.match(ran.stdout, /^넣을 3 · 건너뜀 0 · 사진 이름 가진 메모 1\n$/);
  assertNoMemoText(`${ran.stdout}${ran.stderr}`, memos);

  const db = applySql(readFileSync(output, 'utf8'));
  const body = await listed(db);
  assert.deepEqual(body.memos.map((item) => item.memo.id), ['quote-1', 'photo-1', 'plain-1']);
  assert.deepEqual(body.memos.map((item) => item.sortIndex), [1, 2, 3]);
  assert.deepEqual(body.memos.map((item) => item.memo), memos);

  const row = db.prepare(
    'SELECT json, updated_at, deleted_at, sort_index FROM memos WHERE id = ?',
  ).get('quote-1');
  assert.equal(row.json, JSON.stringify(memos[0]));
  assert.equal(row.updated_at, memos[0].updatedAt);
  assert.equal(row.deleted_at, null);
  assert.equal(row.sort_index, 1);
});

test('휴지통 메모는 deleted_at 을 PUT 과 같이 넣는다', async () => {
  const trashed = fakeMemo({
    id: 'trash-1',
    content: '버린 글',
    deletedAt: '2026-12-15T03:00:00.000Z',
  });
  const { ran, output } = runTool([trashed]);
  assert.equal(ran.status, 0, ran.stderr);
  const db = applySql(readFileSync(output, 'utf8'));
  const row = db.prepare(
    'SELECT json, updated_at, deleted_at FROM memos WHERE id = ?',
  ).get('trash-1');
  assert.equal(row.json, JSON.stringify(trashed));
  assert.equal(row.updated_at, trashed.updatedAt);
  assert.equal(row.deleted_at, trashed.deletedAt);
  const body = await listed(db);
  assert.equal(body.memos.length, 1);
  assert.deepEqual(body.memos[0].memo, trashed);

  await withClient(async (client) => {
    const saved = await client.call({
      method: 'PUT',
      path: '/api/memos/trash-1',
      body: { memo: trashed, sortIndex: 1, baseUpdatedAt: null },
    });
    assert.equal(saved.status, 200);
    const putRow = await client.env.DB.prepare(
      'SELECT json, updated_at, deleted_at FROM memos WHERE id = ?',
    ).bind('trash-1').first();
    assert.equal(putRow.json, row.json);
    assert.equal(putRow.updated_at, row.updated_at);
    assert.equal(putRow.deleted_at, row.deleted_at);
  });
});

test('필수 키가 없거나 2,000,000바이트를 넘는 메모는 건너뛴다', async () => {
  const huge = fakeMemo({ id: 'huge-1', content: '가'.repeat(666667) });
  assert.ok(new TextEncoder().encode(JSON.stringify(huge)).byteLength > MAX_MEMO_JSON);
  const memos = [
    fakeMemo({ id: 'ok-1', content: '남는 글' }),
    { id: 'no-content', isFavorite: false, createdAt: '2026-12-15T00:00:00.000Z', updatedAt: '2026-12-15T00:00:00.000Z' },
    { content: 'id 없음', isFavorite: false, createdAt: '2026-12-15T00:00:00.000Z', updatedAt: '2026-12-15T00:00:00.000Z' },
    fakeMemo({ id: 'bad-fav', content: '즐겨찾기 형 틀림', isFavorite: 'yes' }),
    huge,
    fakeMemo({ id: 'ok-2', content: '다음 글' }),
  ];
  const { ran, output } = runTool(memos);
  assert.equal(ran.status, 0, ran.stderr);
  assert.match(ran.stdout, /^넣을 2 · 건너뜀 4 · 사진 이름 가진 메모 0\n$/);
  assertNoMemoText(`${ran.stdout}${ran.stderr}`, [
    memos[0],
    memos[5],
    { content: '필수빠짐내용' },
  ]);
  const db = applySql(readFileSync(output, 'utf8'));
  const body = await listed(db);
  assert.deepEqual(body.memos.map((item) => item.memo.id), ['ok-1', 'ok-2']);
  assert.deepEqual(body.memos.map((item) => item.sortIndex), [1, 2]);
});

test('두 번 돌려도 이미 있는 메모를 덮지 않는다', async () => {
  const original = fakeMemo({ id: 'keep-edit', content: '백업 글' });
  const { ran, output } = runTool([original]);
  assert.equal(ran.status, 0, ran.stderr);
  const sql = readFileSync(output, 'utf8');
  const db = applySql(sql);

  const edited = fakeMemo({
    id: 'keep-edit',
    content: '웹에서 고친 글',
    updatedAt: '2026-12-16T00:00:00.000Z',
  });
  db.prepare(
    'UPDATE memos SET json = ?, updated_at = ? WHERE id = ?',
  ).run(JSON.stringify(edited), edited.updatedAt, edited.id);

  db.exec(sql);
  const count = db.prepare('SELECT COUNT(*) AS n FROM memos').get();
  assert.equal(count.n, 1);
  const row = db.prepare(
    'SELECT json, updated_at FROM memos WHERE id = ?',
  ).get('keep-edit');
  assert.equal(row.json, JSON.stringify(edited));
  assert.equal(row.updated_at, edited.updatedAt);

  const body = await listed(db);
  assert.equal(body.memos.length, 1);
  assert.equal(body.memos[0].memo.content, '웹에서 고친 글');
});

test('SQL 특수 글자가 있어도 표가 깨지지 않는다', async () => {
  const nasty = fakeMemo({
    id: "id'quote",
    content: "'); DROP TABLE memos; --",
  });
  const { ran, output } = runTool([nasty]);
  assert.equal(ran.status, 0, ran.stderr);
  const db = applySql(readFileSync(output, 'utf8'));
  const body = await listed(db);
  assert.equal(body.memos.length, 1);
  assert.deepEqual(body.memos[0].memo, nasty);
  const tables = db.prepare(
    "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'memos'",
  ).get();
  assert.equal(tables.name, 'memos');
});

test('schema.sql 위에 만든 SQL 을 돌리면 서버 목록 함수가 읽는다', async () => {
  const memos = [fakeMemo({ id: 'schema-1', content: '스키마' })];
  const { ran, output } = runTool(memos);
  assert.equal(ran.status, 0, ran.stderr);
  const wrapped = createDb();
  assert.equal(typeof wrapped.prepare, 'function');
  const db = applySql(readFileSync(output, 'utf8'));
  const body = await listed(db);
  assert.deepEqual(body.memos[0].memo, memos[0]);
});
