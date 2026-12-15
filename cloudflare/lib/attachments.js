import { isValidImageFileName } from './image_name.js';
import { jpegResponse, json } from './http.js';

export const MAX_PHOTO = 8 * 1024 * 1024;

function nameOf(context) {
  const name = context.params?.name;
  return typeof name === 'string' ? name : '';
}

function declaredTooBig(request, limit) {
  const header = request.headers.get('content-length');
  if (header == null || !/^\d+$/.test(header)) return false;
  return Number(header) > limit;
}

function isJpeg(bytes) {
  return bytes.byteLength >= 3
    && bytes[0] === 0xff
    && bytes[1] === 0xd8
    && bytes[2] === 0xff;
}

async function photoInUse(env, name) {
  const listed = await env.DB.prepare('SELECT json FROM memos').all();
  for (const row of listed?.results ?? []) {
    let memo;
    try {
      memo = JSON.parse(row.json);
    } catch {
      return true;
    }
    if (!memo || typeof memo !== 'object' || Array.isArray(memo)) return true;
    if (!Array.isArray(memo.images)) continue;
    if (memo.images.some((item) => item === name)) return true;
  }
  return false;
}

export async function getAttachment(context) {
  const name = nameOf(context);
  if (!isValidImageFileName(name)) return json({ error: 'bad_request' }, 400);
  const bytes = await context.env.PHOTOS.get(name, { type: 'arrayBuffer' });
  if (bytes == null) return json({ error: 'not_found' }, 404);
  return jpegResponse(bytes);
}

export async function putAttachment(context) {
  const name = nameOf(context);
  if (!isValidImageFileName(name)) return json({ error: 'bad_request' }, 400);
  if (declaredTooBig(context.request, MAX_PHOTO)) return json({ error: 'too_large' }, 413);
  const raw = await context.request.arrayBuffer();
  if (raw.byteLength > MAX_PHOTO) return json({ error: 'too_large' }, 413);
  const bytes = new Uint8Array(raw);
  if (!isJpeg(bytes)) return json({ error: 'bad_request' }, 400);
  const existing = await context.env.PHOTOS.get(name, { type: 'arrayBuffer' });
  if (existing != null) return json({ ok: true }, 200);
  await context.env.PHOTOS.put(name, bytes);
  return json({ ok: true }, 200);
}

export async function deleteAttachment(context) {
  const name = nameOf(context);
  if (!isValidImageFileName(name)) return json({ error: 'bad_request' }, 400);
  if (await photoInUse(context.env, name)) return json({ error: 'conflict' }, 409);
  await context.env.PHOTOS.delete(name);
  return json({ ok: true }, 200);
}
