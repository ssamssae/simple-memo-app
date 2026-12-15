import { json } from './http.js';

export const MAX_MEMO_JSON = 2_000_000;
const MAX_BODY = MAX_MEMO_JSON + 200_000;

function changesOf(result) {
  return Number(result?.meta?.changes ?? result?.changes ?? 0);
}

function memoOk(memo, id) {
  if (!memo || typeof memo !== 'object' || Array.isArray(memo)) return false;
  if (typeof id !== 'string' || id.length === 0) return false;
  if (typeof memo.id !== 'string' || memo.id !== id) return false;
  if (typeof memo.content !== 'string') return false;
  if (typeof memo.isFavorite !== 'boolean') return false;
  if (typeof memo.createdAt !== 'string') return false;
  if (typeof memo.updatedAt !== 'string') return false;
  return true;
}

async function readStored(env, id) {
  const row = await env.DB.prepare(
    'SELECT json, sort_index FROM memos WHERE id = ?',
  ).bind(id).first();
  if (!row || typeof row.json !== 'string') return null;
  try {
    return { memo: JSON.parse(row.json), sortIndex: row.sort_index };
  } catch {
    return null;
  }
}

function conflict(stored) {
  if (!stored) return json({ error: 'conflict' }, 409);
  return json({ memo: stored.memo, sortIndex: stored.sortIndex }, 409);
}

export async function listMemos(context) {
  const listed = await context.env.DB.prepare(
    'SELECT json, sort_index FROM memos ORDER BY sort_index ASC, id ASC',
  ).all();
  const memos = [];
  for (const row of listed?.results ?? []) {
    memos.push({ memo: JSON.parse(row.json), sortIndex: row.sort_index });
  }
  return json({ memos }, 200);
}

export async function saveMemo(context) {
  const id = context.params?.id;
  const raw = await context.request.arrayBuffer();
  if (raw.byteLength > MAX_BODY) return json({ error: 'too_large' }, 413);

  let body;
  try {
    body = JSON.parse(new TextDecoder().decode(raw));
  } catch {
    return json({ error: 'bad_request' }, 400);
  }
  if (!body || typeof body !== 'object' || Array.isArray(body)) {
    return json({ error: 'bad_request' }, 400);
  }
  if (!('memo' in body) || !('sortIndex' in body) || !('baseUpdatedAt' in body)) {
    return json({ error: 'bad_request' }, 400);
  }
  const { memo, sortIndex, baseUpdatedAt } = body;
  if (!memoOk(memo, id)) return json({ error: 'bad_request' }, 400);
  if (typeof sortIndex !== 'number' || !Number.isFinite(sortIndex)) {
    return json({ error: 'bad_request' }, 400);
  }
  if (!(baseUpdatedAt === null || typeof baseUpdatedAt === 'string')) {
    return json({ error: 'bad_request' }, 400);
  }

  const jsonText = JSON.stringify(memo);
  if (new TextEncoder().encode(jsonText).byteLength > MAX_MEMO_JSON) {
    return json({ error: 'too_large' }, 413);
  }
  const deletedAt = typeof memo.deletedAt === 'string' ? memo.deletedAt : null;

  // 한 문장으로 끝낸다. null 이면 없을 때만 넣는다.
  // 문자열이면 저장된 updated_at 글자가 같을 때만 바꾼다. 시각 크기는 보지 않는다.
  const written = await context.env.DB.prepare(`
    INSERT INTO memos (id, json, updated_at, deleted_at, sort_index)
    SELECT ?1, ?2, ?3, ?4, ?5
    WHERE ?6 IS NULL OR EXISTS (SELECT 1 FROM memos WHERE id = ?1)
    ON CONFLICT(id) DO UPDATE SET
      json = excluded.json,
      updated_at = excluded.updated_at,
      deleted_at = excluded.deleted_at,
      sort_index = excluded.sort_index
    WHERE memos.updated_at = ?6
  `).bind(id, jsonText, memo.updatedAt, deletedAt, sortIndex, baseUpdatedAt).run();

  if (changesOf(written) === 1) {
    return json({ memo: JSON.parse(jsonText), sortIndex }, 200);
  }
  return conflict(await readStored(context.env, id));
}

export async function removeMemo(context) {
  const id = context.params?.id;
  if (typeof id !== 'string' || id.length === 0) return json({ error: 'bad_request' }, 400);
  const url = new URL(context.request.url);
  if (!url.searchParams.has('baseUpdatedAt')) return json({ error: 'bad_request' }, 400);
  const baseUpdatedAt = url.searchParams.get('baseUpdatedAt');
  const written = await context.env.DB.prepare(`
    DELETE FROM memos
    WHERE id = ? AND updated_at = ? AND deleted_at IS NOT NULL
  `).bind(id, baseUpdatedAt).run();
  if (changesOf(written) === 1) return json({ ok: true }, 200);
  return conflict(await readStored(context.env, id));
}
