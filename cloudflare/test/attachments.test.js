import assert from 'node:assert/strict';
import { test } from 'node:test';
import { MAX_PHOTO } from '../lib/attachments.js';
import { isValidImageFileName } from '../lib/image_name.js';
import { jpegBytes, memo, withClient } from '../testing/client.js';

test('사진 이름 규칙은 앱과 같다', () => {
  assert.equal(isValidImageFileName('3f2a-1.jpg'), true);
  assert.equal(isValidImageFileName('.hidden'), false);
  assert.equal(isValidImageFileName('a..b.jpg'), false);
  assert.equal(isValidImageFileName('a/b.jpg'), false);
  assert.equal(isValidImageFileName(''), false);
  assert.equal(isValidImageFileName('a.jpg\n'), false);
  assert.equal(isValidImageFileName('a .jpg'), false);
  assert.equal(isValidImageFileName('A'.repeat(128)), true);
  assert.equal(isValidImageFileName('A'.repeat(129)), false);
  assert.equal(MAX_PHOTO, 8 * 1024 * 1024);
});

test('사진을 올리고 읽는다', async () => {
  await withClient(async (client) => {
    const bytes = jpegBytes(32, 7);
    const saved = await client.call({
      method: 'PUT',
      path: '/api/attachments/3f2a-1.jpg',
      body: bytes,
    });
    assert.equal(saved.status, 200);
    assert.equal(saved.headers.get('cache-control'), 'no-store');
    assert.deepEqual(await saved.json(), { ok: true });
    const read = await client.call({ method: 'GET', path: '/api/attachments/3f2a-1.jpg' });
    assert.equal(read.status, 200);
    assert.equal(read.headers.get('content-type'), 'image/jpeg');
    assert.equal(read.headers.get('x-content-type-options'), 'nosniff');
    assert.equal(read.headers.get('cache-control'), 'no-store');
    assert.deepEqual(new Uint8Array(await read.arrayBuffer()), bytes);
  });
});

test('같은 이름의 사진은 내용을 바꾸지 않고 200이다', async () => {
  await withClient(async (client) => {
    const first = jpegBytes(32, 1);
    const second = jpegBytes(32, 2);
    assert.equal((await client.call({
      method: 'PUT',
      path: '/api/attachments/pic.jpg',
      body: first,
    })).status, 200);
    const again = await client.call({
      method: 'PUT',
      path: '/api/attachments/pic.jpg',
      body: second,
    });
    assert.equal(again.status, 200);
    const read = await client.call({ method: 'GET', path: '/api/attachments/pic.jpg' });
    assert.deepEqual(new Uint8Array(await read.arrayBuffer()), first);
  });
});

test('8MB 이하는 저장하고 넘으면 413이다', async () => {
  await withClient(async (client) => {
    const exact = jpegBytes(MAX_PHOTO, 9);
    assert.equal((await client.call({
      method: 'PUT',
      path: '/api/attachments/exact.jpg',
      body: exact,
    })).status, 200);
    const over = jpegBytes(MAX_PHOTO + 1, 4);
    const rejected = await client.call({
      method: 'PUT',
      path: '/api/attachments/over.jpg',
      body: over,
    });
    assert.equal(rejected.status, 413);
    const missing = await client.call({ method: 'GET', path: '/api/attachments/over.jpg' });
    assert.equal(missing.status, 404);
  });
});

test('JPEG 앞바이트가 아니거나 이름이 규칙 밖이면 400이다', async () => {
  await withClient(async (client) => {
    const badMagic = await client.call({
      method: 'PUT',
      path: '/api/attachments/pic.jpg',
      body: new Uint8Array([1, 2, 3, 4]),
    });
    assert.equal(badMagic.status, 400);
    const shortMagic = await client.call({
      method: 'PUT',
      path: '/api/attachments/pic.jpg',
      body: new Uint8Array([0xff, 0xd8]),
    });
    assert.equal(shortMagic.status, 400);
    const names = [
      'a..b.jpg',
      '.hidden',
      'a%20.jpg',
      `${'A'.repeat(129)}`,
      'a.jpg%0a',
      '%2e%2e%2fx.jpg',
    ];
    for (const name of names) {
      const response = await client.call({
        method: 'PUT',
        path: `/api/attachments/${name}`,
        body: jpegBytes(),
      });
      assert.equal(response.status, 400, name);
    }
    const missing = await client.call({ method: 'GET', path: '/api/attachments/pic.jpg' });
    assert.equal(missing.status, 404);
  });
});

test('메모가 쓰는 사진은 휴지통이어도 삭제하면 409이다', async () => {
  await withClient(async (client) => {
    const bytes = jpegBytes(24, 5);
    assert.equal((await client.call({
      method: 'PUT',
      path: '/api/attachments/pic.jpg',
      body: bytes,
    })).status, 200);
    const note = memo({
      content: '사진 메모',
      images: ['pic.jpg'],
      deletedAt: '2026-12-15T12:00:00.000',
    });
    assert.equal((await client.call({
      method: 'PUT',
      path: '/api/memos/m1',
      body: { memo: note, sortIndex: 1, baseUpdatedAt: null },
    })).status, 200);
    const denied = await client.call({ method: 'DELETE', path: '/api/attachments/pic.jpg' });
    assert.equal(denied.status, 409);
    const read = await client.call({ method: 'GET', path: '/api/attachments/pic.jpg' });
    assert.equal(read.status, 200);
    assert.deepEqual(new Uint8Array(await read.arrayBuffer()), bytes);
  });
});

test('본문에 이름만 있고 사진 목록에 없으면 사진을 지운다', async () => {
  await withClient(async (client) => {
    assert.equal((await client.call({
      method: 'PUT',
      path: '/api/attachments/pic.jpg',
      body: jpegBytes(),
    })).status, 200);
    const note = memo({ content: 'see pic.jpg', images: ['other.jpg'] });
    assert.equal((await client.call({
      method: 'PUT',
      path: '/api/memos/m1',
      body: { memo: note, sortIndex: 1, baseUpdatedAt: null },
    })).status, 200);
    const removed = await client.call({ method: 'DELETE', path: '/api/attachments/pic.jpg' });
    assert.equal(removed.status, 200);
    const missing = await client.call({ method: 'GET', path: '/api/attachments/pic.jpg' });
    assert.equal(missing.status, 404);
  });
});

test('메모를 영구삭제한 뒤의 사진은 지울 수 있다', async () => {
  await withClient(async (client) => {
    assert.equal((await client.call({
      method: 'PUT',
      path: '/api/attachments/pic.jpg',
      body: jpegBytes(),
    })).status, 200);
    const note = memo({
      images: ['pic.jpg'],
      updatedAt: 'T9',
      deletedAt: '2026-12-15T12:00:00.000',
    });
    assert.equal((await client.call({
      method: 'PUT',
      path: '/api/memos/m1',
      body: { memo: note, sortIndex: 1, baseUpdatedAt: null },
    })).status, 200);
    assert.equal((await client.call({
      method: 'DELETE',
      path: '/api/memos/m1?baseUpdatedAt=T9',
    })).status, 200);
    assert.equal((await client.call({
      method: 'DELETE',
      path: '/api/attachments/pic.jpg',
    })).status, 200);
    assert.equal((await client.call({
      method: 'GET',
      path: '/api/attachments/pic.jpg',
    })).status, 404);
  });
});
