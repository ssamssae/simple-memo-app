import assert from 'node:assert/strict';
import { test } from 'node:test';
import { expireAuthCache } from '../lib/auth.js';
import {
  AUD,
  claimsFor,
  EMAIL,
  makeKey,
  memo,
  signJwt,
  silenceConsole,
  testKey,
  withClient,
} from '../testing/client.js';

test('환경값이 없으면 503이고 인증서 주소를 부르지 않는다', async () => {
  const names = ['ACCESS_TEAM_DOMAIN', 'ACCESS_AUD', 'ALLOWED_EMAIL', 'DB', 'PHOTOS'];
  for (const name of names) {
    await withClient(async (client) => {
      const response = await client.call({ method: 'GET', path: '/api/memos' });
      assert.equal(response.status, 503, name);
      assert.equal(response.headers.get('cache-control'), 'no-store');
      assert.deepEqual(await response.json(), { error: 'unavailable' });
      assert.equal(client.jwks.calls.length, 0, name);
    }, { env: { [name]: undefined } });
  }
});

test('토큰이 없으면 401', async () => {
  await withClient(async (client) => {
    const response = await client.call({ token: null, method: 'GET', path: '/api/memos' });
    const text = await response.text();
    assert.equal(response.status, 401);
    assert.equal(text.includes(EMAIL), false);
    assert.equal(client.jwks.calls.length, 0);
  });
});

test('서명이 틀리면 401', async () => {
  await withClient(async (client) => {
    const [header, payload, signature] = client.token.split('.');
    const index = signature.length - 2;
    const flipped = signature[index] === 'a' ? 'b' : 'a';
    const bad = `${header}.${payload}.${signature.slice(0, index)}${flipped}${signature.slice(index + 1)}`;
    const response = await client.call({ token: bad, method: 'GET', path: '/api/memos' });
    assert.equal(response.status, 401);
  });
});

test('alg none 은 401', async () => {
  await withClient(async (client) => {
    const header = Buffer.from(JSON.stringify({ alg: 'none', kid: 'test-key' })).toString('base64url');
    const payload = Buffer.from(JSON.stringify(claimsFor(client.env))).toString('base64url');
    const response = await client.call({ token: `${header}.${payload}.`, method: 'GET', path: '/api/memos' });
    assert.equal(response.status, 401);
  });
});

test('aud 가 다르면 401', async () => {
  await withClient(async (client) => {
    const response = await client.call({ method: 'GET', path: '/api/memos' });
    assert.equal(response.status, 401);
  }, { claims: { aud: 'other-aud' } });
});

test('aud 배열에 기대값이 있으면 통과한다', async () => {
  await withClient(async (client) => {
    const response = await client.call({ method: 'GET', path: '/api/memos' });
    assert.equal(response.status, 200);
  }, { claims: { aud: ['other-aud', AUD] } });
});

test('iss 가 다르면 401', async () => {
  await withClient(async (client) => {
    const response = await client.call({ method: 'GET', path: '/api/memos' });
    assert.equal(response.status, 401);
  }, { claims: { iss: 'https://evil.example' } });
});

test('만료되면 401', async () => {
  const now = Math.floor(Date.now() / 1000);
  await withClient(async (client) => {
    const response = await client.call({ method: 'GET', path: '/api/memos' });
    assert.equal(response.status, 401);
  }, { claims: { exp: now - 10 } });
});

test('nbf 가 미래면 401', async () => {
  const now = Math.floor(Date.now() / 1000);
  await withClient(async (client) => {
    const response = await client.call({ method: 'GET', path: '/api/memos' });
    assert.equal(response.status, 401);
  }, { claims: { nbf: now + 3600, exp: now + 7200 } });
});

test('다른 메일은 403이고 응답에 메일을 적지 않는다', async () => {
  await withClient(async (client) => {
    const token = signJwt(
      client.key.privateKey,
      client.key.kid,
      claimsFor(client.env, { email: 'other@example.com' }),
    );
    const response = await client.call({
      token,
      method: 'PUT',
      path: '/api/memos/m1',
      body: { memo: memo(), sortIndex: 1, baseUpdatedAt: null },
    });
    const text = await response.text();
    assert.equal(response.status, 403);
    assert.equal(text.includes('other@example.com'), false);
    assert.equal(text.includes(EMAIL), false);
    const saved = await client.call({ method: 'GET', path: '/api/memos' });
    assert.deepEqual(await saved.json(), { memos: [] });
  });
});

test('메일 대소문자는 같은 사람으로 본다', async () => {
  await withClient(async (client) => {
    const response = await client.call({ method: 'GET', path: '/api/memos' });
    assert.equal(response.status, 200);
  }, {
    env: { ALLOWED_EMAIL: 'Owner@Example.com' },
    claims: { email: 'owner@example.com' },
  });
});

test('서명이 틀린 다른 메일 토큰은 403이 아니라 401', async () => {
  const other = makeKey('test-key');
  await withClient(async (client) => {
    const token = signJwt(other.privateKey, other.kid, claimsFor(client.env, { email: 'other@example.com' }));
    const response = await client.call({ token, method: 'GET', path: '/api/memos' });
    const text = await response.text();
    assert.equal(response.status, 401);
    assert.equal(text.includes('other@example.com'), false);
  });
});

test('다른 출처의 쓰기는 403이고 읽기는 받는다', async () => {
  await withClient(async (client) => {
    const put = await client.call({
      method: 'PUT',
      path: '/api/memos/m1',
      origin: 'https://evil.example',
      body: { memo: memo(), sortIndex: 1, baseUpdatedAt: null },
    });
    assert.equal(put.status, 403);
    const del = await client.call({
      method: 'DELETE',
      path: '/api/memos/m1?baseUpdatedAt=2026-12-15T09:00:00.000',
      origin: 'https://evil.example',
    });
    assert.equal(del.status, 403);
    const bare = await client.call({
      method: 'PUT',
      path: '/api/memos/m1',
      origin: null,
      body: { memo: memo(), sortIndex: 1, baseUpdatedAt: null },
    });
    assert.equal(bare.status, 403);
    const read = await client.call({
      method: 'GET',
      path: '/api/memos',
      origin: 'https://evil.example',
    });
    assert.equal(read.status, 200);
    assert.deepEqual(await read.json(), { memos: [] });
  });
});

test('JWKS 는 1시간 동안 다시 받지 않고 시간이 지나면 다시 받는다', async () => {
  await withClient(async (client) => {
    assert.equal((await client.call({ method: 'GET', path: '/api/memos' })).status, 200);
    assert.equal((await client.call({ method: 'GET', path: '/api/memos' })).status, 200);
    assert.equal(client.jwks.calls.length, 1);
    assert.equal(client.jwks.calls[0].url, 'https://team.example/cdn-cgi/access/certs');
    expireAuthCache();
    assert.equal((await client.call({ method: 'GET', path: '/api/memos' })).status, 200);
    assert.equal(client.jwks.calls.length, 2);
  });
});

test('모르는 kid 는 한 번만 다시 받은 뒤 그 열쇠를 쓴다', async () => {
  const rotated = makeKey('rotated');
  await withClient(async (client) => {
    const token = signJwt(rotated.privateKey, rotated.kid, claimsFor(client.env));
    const first = await client.call({ token, method: 'GET', path: '/api/memos' });
    assert.equal(first.status, 200);
    assert.equal(client.jwks.calls.length, 2);
    const second = await client.call({ token, method: 'GET', path: '/api/memos' });
    assert.equal(second.status, 200);
    assert.equal(client.jwks.calls.length, 2);
  }, {
    keys(count) {
      if (count > 3) throw new Error('jwks refresh loop');
      return count === 1 ? [testKey().jwk] : [testKey().jwk, rotated.jwk];
    },
  });
});

test('다시 받아도 모르는 kid 면 401이고 같은 요청에서 반복하지 않는다', async () => {
  const rotated = makeKey('rotated');
  await withClient(async (client) => {
    const token = signJwt(rotated.privateKey, rotated.kid, claimsFor(client.env));
    const response = await client.call({ token, method: 'GET', path: '/api/memos' });
    assert.equal(response.status, 401);
    assert.equal(client.jwks.calls.length, 2);
  }, {
    keys(count) {
      if (count > 3) throw new Error('jwks refresh loop');
      return [testKey().jwk];
    },
  });
});

test('로그에 토큰, 메일, 메모 내용을 찍지 않는다', async () => {
  const logs = silenceConsole();
  try {
    await withClient(async (client) => {
      const saved = await client.call({
        method: 'PUT',
        path: '/api/memos/m1',
        body: {
          memo: memo({ content: 'memo-secret-pineapple' }),
          sortIndex: 1,
          baseUpdatedAt: null,
        },
      });
      assert.equal(saved.status, 200);
    });
  } finally {
    logs.restore();
  }
  const text = logs.seen.join('\n');
  assert.equal(text.includes('memo-secret-pineapple'), false);
  assert.equal(text.includes(EMAIL), false);
  assert.equal(text.includes('eyJ'), false);
});
