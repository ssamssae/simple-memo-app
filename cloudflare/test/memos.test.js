import assert from 'node:assert/strict';
import { test } from 'node:test';
import { MAX_MEMO_JSON } from '../lib/memos.js';
import { createDb, memo, silenceConsole, withClient } from '../testing/client.js';

function watchDb(raw) {
  const sqls = [];
  function tracked(statement, sql, params) {
    return {
      bind(...args) {
        return tracked(statement, sql, args);
      },
      async run() {
        sqls.push(sql.trim());
        return params.length === 0 ? statement.run() : statement.bind(...params).run();
      },
      async all() {
        sqls.push(sql.trim());
        return params.length === 0 ? statement.all() : statement.bind(...params).all();
      },
      async first() {
        sqls.push(sql.trim());
        return params.length === 0 ? statement.first() : statement.bind(...params).first();
      },
    };
  }
  return {
    sqls,
    db: {
      prepare(sql) {
        return tracked(raw.prepare(sql), sql, []);
      },
    },
  };
}

async function put(client, body, id = body.memo.id) {
  return client.call({
    method: 'PUT',
    path: `/api/memos/${encodeURIComponent(id)}`,
    body,
  });
}

test('메모 JSON 한도는 2,000,000바이트다', () => {
  assert.equal(MAX_MEMO_JSON, 2_000_000);
});

test('새 메모를 저장한 뒤 읽고 모르는 키를 남긴다', async () => {
  await withClient(async (client) => {
    const note = memo({
      content: '첫 줄',
      isFavorite: true,
      images: ['pic.jpg'],
      favoriteAnchorId: 'anchor-1',
      customNote: { keep: true, tags: ['a', false] },
    });
    const saved = await put(client, { memo: note, sortIndex: 1.5, baseUpdatedAt: null });
    assert.equal(saved.status, 200);
    assert.equal(saved.headers.get('cache-control'), 'no-store');
    const listed = await client.call({ method: 'GET', path: '/api/memos' });
    assert.equal(listed.status, 200);
    assert.equal(listed.headers.get('cache-control'), 'no-store');
    const body = await listed.json();
    assert.equal(body.memos.length, 1);
    assert.equal(body.memos[0].sortIndex, 1.5);
    assert.deepEqual(body.memos[0].memo, note);
    const column = await client.env.DB.prepare(
      'SELECT updated_at, deleted_at FROM memos WHERE id = ?',
    ).bind('m1').first();
    assert.equal(column.updated_at, note.updatedAt);
    assert.equal(column.deleted_at, null);
  });
});

test('sort_index 오름차순으로 돌려준다', async () => {
  await withClient(async (client) => {
    assert.equal((await put(client, {
      memo: memo({ id: 'b', content: '나중' }),
      sortIndex: 2,
      baseUpdatedAt: null,
    }, 'b')).status, 200);
    assert.equal((await put(client, {
      memo: memo({ id: 'a', content: '먼저' }),
      sortIndex: 1,
      baseUpdatedAt: null,
    }, 'a')).status, 200);
    const body = await (await client.call({ method: 'GET', path: '/api/memos' })).json();
    assert.deepEqual(body.memos.map((item) => item.memo.id), ['a', 'b']);
  });
});

test('시각처럼 안 보이는 updatedAt 글자도 글자 그대로 비교한다', async () => {
  await withClient(async (client) => {
    const note = memo({ updatedAt: 'not-a-time' });
    assert.equal((await put(client, { memo: note, sortIndex: 1, baseUpdatedAt: null })).status, 200);
    const next = memo({ updatedAt: 'still-not-a-time', content: '고침' });
    const saved = await put(client, { memo: next, sortIndex: 1, baseUpdatedAt: 'not-a-time' });
    assert.equal(saved.status, 200);
    const rejected = await put(client, {
      memo: memo({ updatedAt: 'third', content: '거절' }),
      sortIndex: 1,
      baseUpdatedAt: 'not-a-tim',
    });
    assert.equal(rejected.status, 409);
    assert.equal((await rejected.json()).memo.content, '고침');
  });
});

test('baseUpdatedAt 이 다르면 409이고 서버 메모는 그대로다', async () => {
  await withClient(async (client) => {
    const note = memo({ content: '원래' });
    assert.equal((await put(client, { memo: note, sortIndex: 4, baseUpdatedAt: null })).status, 200);
    const rejected = await put(client, {
      memo: memo({ content: '덮어쓰기', updatedAt: '2026-12-15T10:00:00.000' }),
      sortIndex: 9,
      baseUpdatedAt: '2026-12-15T08:00:00.000',
    });
    assert.equal(rejected.status, 409);
    const conflict = await rejected.json();
    assert.equal(conflict.memo.content, '원래');
    assert.equal(conflict.memo.updatedAt, note.updatedAt);
    assert.equal(conflict.sortIndex, 4);
    const listed = await (await client.call({ method: 'GET', path: '/api/memos' })).json();
    assert.equal(listed.memos[0].memo.content, '원래');
    assert.equal(listed.memos[0].sortIndex, 4);
  });
});

test('같은 base 로 두 번 저장하면 한 번만 성공한다', async () => {
  await withClient(async (client) => {
    const first = memo({ content: '하나', updatedAt: 'T1' });
    assert.equal((await put(client, { memo: first, sortIndex: 1, baseUpdatedAt: null })).status, 200);
    const second = memo({ content: '둘', updatedAt: 'T2' });
    assert.equal((await put(client, { memo: second, sortIndex: 1, baseUpdatedAt: 'T1' })).status, 200);
    const third = await put(client, {
      memo: memo({ content: '셋', updatedAt: 'T3' }),
      sortIndex: 1,
      baseUpdatedAt: 'T1',
    });
    assert.equal(third.status, 409);
    const conflict = await third.json();
    assert.equal(conflict.memo.content, '둘');
    assert.equal(conflict.memo.updatedAt, 'T2');
    const again = await put(client, {
      memo: memo({ content: '넷', updatedAt: 'T4' }),
      sortIndex: 1,
      baseUpdatedAt: null,
    });
    assert.equal(again.status, 409);
    assert.equal((await again.json()).memo.content, '둘');
  });
});

test('같은 base 의 동시 저장은 SQL 한 문장으로 한 번만 성공한다', async () => {
  const watched = watchDb(createDb());
  await withClient(async (client) => {
    const [left, right] = await Promise.all([
      put(client, { memo: memo({ content: 'A', updatedAt: 'TA' }), sortIndex: 1, baseUpdatedAt: null }),
      put(client, { memo: memo({ content: 'B', updatedAt: 'TB' }), sortIndex: 2, baseUpdatedAt: null }),
    ]);
    const statuses = [left.status, right.status].sort();
    assert.deepEqual(statuses, [200, 409]);
    assert.equal(watched.sqls.length, 3);
    assert.match(watched.sqls[0], /^INSERT\b/);
    assert.match(watched.sqls[1], /^INSERT\b/);
    assert.match(watched.sqls[2], /^SELECT\b/);
    const listed = await (await client.call({ method: 'GET', path: '/api/memos' })).json();
    assert.equal(listed.memos.length, 1);
    const winner = listed.memos[0].memo.content;
    assert.ok(winner === 'A' || winner === 'B');
    const loser = winner === 'A' ? right : left;
    assert.equal((await loser.json()).memo.content, winner);
  }, { env: { DB: watched.db } });
});

test('없는 메모를 base 와 함께 쓰면 만들지 않는다', async () => {
  await withClient(async (client) => {
    const response = await put(client, {
      memo: memo({ content: '유령' }),
      sortIndex: 1,
      baseUpdatedAt: 'T1',
    });
    assert.equal(response.status, 409);
    assert.deepEqual(await response.json(), { error: 'conflict' });
    const listed = await (await client.call({ method: 'GET', path: '/api/memos' })).json();
    assert.equal(listed.memos.length, 0);
  });
});

test('휴지통이 아닌 메모 삭제는 409이다', async () => {
  await withClient(async (client) => {
    const note = memo({ content: '살아 있음', updatedAt: 'T1' });
    assert.equal((await put(client, { memo: note, sortIndex: 1, baseUpdatedAt: null })).status, 200);
    const response = await client.call({
      method: 'DELETE',
      path: '/api/memos/m1?baseUpdatedAt=T1',
    });
    assert.equal(response.status, 409);
    assert.equal((await response.json()).memo.content, '살아 있음');
    const listed = await (await client.call({ method: 'GET', path: '/api/memos' })).json();
    assert.equal(listed.memos.length, 1);
  });
});

test('휴지통 메모만 영구삭제하고 목록에는 휴지통도 포함한다', async () => {
  await withClient(async (client) => {
    const note = memo({
      content: '버림',
      updatedAt: 'T9',
      deletedAt: '2026-12-15T12:00:00.000',
    });
    assert.equal((await put(client, { memo: note, sortIndex: 3, baseUpdatedAt: null })).status, 200);
    const listed = await (await client.call({ method: 'GET', path: '/api/memos' })).json();
    assert.equal(listed.memos[0].memo.deletedAt, note.deletedAt);
    const wrong = await client.call({
      method: 'DELETE',
      path: '/api/memos/m1?baseUpdatedAt=다른글자',
    });
    assert.equal(wrong.status, 409);
    const removed = await client.call({
      method: 'DELETE',
      path: '/api/memos/m1?baseUpdatedAt=T9',
    });
    assert.equal(removed.status, 200);
    assert.deepEqual(await removed.json(), { ok: true });
    const after = await (await client.call({ method: 'GET', path: '/api/memos' })).json();
    assert.deepEqual(after.memos, []);
  });
});

test('주소 id 와 본문 id 가 다르거나 필수 키가 틀리면 400이다', async () => {
  await withClient(async (client) => {
    const mismatch = await put(client, {
      memo: memo({ id: 'm2' }),
      sortIndex: 1,
      baseUpdatedAt: null,
    }, 'm1');
    assert.equal(mismatch.status, 400);
    const missing = await put(client, {
      memo: { id: 'm1', isFavorite: false, createdAt: 'T', updatedAt: 'T' },
      sortIndex: 1,
      baseUpdatedAt: null,
    });
    assert.equal(missing.status, 400);
    const wrongType = await put(client, {
      memo: memo({ isFavorite: 'false' }),
      sortIndex: 1,
      baseUpdatedAt: null,
    });
    assert.equal(wrongType.status, 400);
    const badBase = await put(client, {
      memo: memo(),
      sortIndex: 1,
      baseUpdatedAt: 0,
    });
    assert.equal(badBase.status, 400);
    const noBase = await client.call({
      method: 'PUT',
      path: '/api/memos/m1',
      body: { memo: memo(), sortIndex: 1 },
    });
    assert.equal(noBase.status, 400);
    const listed = await (await client.call({ method: 'GET', path: '/api/memos' })).json();
    assert.equal(listed.memos.length, 0);
  });
});

test('메모 JSON 이 2,000,000바이트를 넘으면 413이고 저장하지 않는다', async () => {
  await withClient(async (client) => {
    const note = memo({ content: '가'.repeat(666667) });
    const encoded = new TextEncoder().encode(JSON.stringify(note));
    assert.ok(encoded.byteLength > MAX_MEMO_JSON);
    const response = await put(client, { memo: note, sortIndex: 1, baseUpdatedAt: null });
    assert.equal(response.status, 413);
    const text = await response.text();
    assert.equal(text.includes('가'), false);
    const listed = await (await client.call({ method: 'GET', path: '/api/memos' })).json();
    assert.equal(listed.memos.length, 0);
  });
});

test('저장 실패의 예외 글은 응답과 로그에 나오지 않는다', async () => {
  const logs = silenceConsole();
  const db = {
    prepare() {
      return {
        bind() {
          return {
            async run() {
              throw new Error('memo-secret-pineapple');
            },
            async all() {
              throw new Error('memo-secret-pineapple');
            },
            async first() {
              throw new Error('memo-secret-pineapple');
            },
          };
        },
      };
    },
  };
  try {
    await withClient(async (client) => {
      const response = await put(client, { memo: memo(), sortIndex: 1, baseUpdatedAt: null });
      const text = await response.text();
      assert.equal(response.status, 500);
      assert.equal(text.includes('memo-secret-pineapple'), false);
      assert.deepEqual(JSON.parse(text), { error: 'server_error' });
    }, { env: { DB: db } });
  } finally {
    logs.restore();
  }
  assert.equal(logs.seen.join('\n').includes('memo-secret-pineapple'), false);
});
