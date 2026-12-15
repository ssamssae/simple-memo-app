import { createSign, generateKeyPairSync } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { DatabaseSync } from 'node:sqlite';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { onRequestGet as getAttachment, onRequestPut as putAttachment, onRequestDelete as deleteAttachment } from '../functions/api/attachments/[name].js';
import { onRequest as gate } from '../functions/api/_middleware.js';
import { onRequestPut as putMemo, onRequestDelete as deleteMemo } from '../functions/api/memos/[id].js';
import { onRequestGet as listMemos } from '../functions/api/memos/index.js';
import { resetAuthCache } from '../lib/auth.js';
import { json } from '../lib/http.js';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const schema = readFileSync(join(root, 'schema.sql'), 'utf8');

export const ORIGIN = 'https://memo.example';
export const TEAM = 'team.example';
export const AUD = 'aud-example';
export const EMAIL = 'owner@example.com';

globalThis.fetch = async (input) => {
  throw new Error(`external fetch blocked: ${String(input)}`);
};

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

export function createDb() {
  const db = new DatabaseSync(':memory:');
  db.exec(schema);
  return {
    prepare(sql) {
      return statementApi(db.prepare(sql), []);
    },
  };
}

export function createKv() {
  const map = new Map();
  return {
    async get(key, options) {
      const value = map.get(key);
      if (!value) return null;
      if (options?.type === 'arrayBuffer') {
        return value.buffer.slice(value.byteOffset, value.byteOffset + value.byteLength);
      }
      return value;
    },
    async put(key, value) {
      const bytes = value instanceof Uint8Array ? new Uint8Array(value) : new Uint8Array(value);
      map.set(key, bytes);
    },
    async delete(key) {
      map.delete(key);
    },
  };
}

export function makeKey(kid) {
  const { publicKey, privateKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
  const jwk = publicKey.export({ format: 'jwk' });
  jwk.kid = kid;
  jwk.alg = 'RS256';
  jwk.use = 'sig';
  return { jwk, privateKey, kid };
}

let cachedKey;
export function testKey() {
  if (!cachedKey) cachedKey = makeKey('test-key');
  return cachedKey;
}

export function signJwt(privateKey, kid, claims) {
  const header = Buffer.from(JSON.stringify({ alg: 'RS256', kid, typ: 'JWT' })).toString('base64url');
  const payload = Buffer.from(JSON.stringify(claims)).toString('base64url');
  const data = `${header}.${payload}`;
  const signer = createSign('RSA-SHA256');
  signer.update(data);
  signer.end();
  return `${data}.${signer.sign(privateKey).toString('base64url')}`;
}

export function claimsFor(env, over = {}) {
  const now = Math.floor(Date.now() / 1000);
  return {
    iss: `https://${env.ACCESS_TEAM_DOMAIN}`,
    aud: env.ACCESS_AUD,
    exp: now + 600,
    nbf: now - 60,
    email: env.ALLOWED_EMAIL,
    ...over,
  };
}

export function makeEnv(patch = {}) {
  const env = {
    ACCESS_TEAM_DOMAIN: TEAM,
    ACCESS_AUD: AUD,
    ALLOWED_EMAIL: EMAIL,
    DB: createDb(),
    PHOTOS: createKv(),
  };
  for (const [key, value] of Object.entries(patch)) {
    if (value === undefined) delete env[key];
    else env[key] = value;
  }
  return env;
}

function useJwks(source) {
  const calls = [];
  const previous = globalThis.fetch;
  globalThis.fetch = async (input, init) => {
    const url = String(input instanceof Request ? input.url : input);
    calls.push({ url, method: init?.method ?? 'GET' });
    if (!/^https:\/\/[A-Za-z0-9.-]+\/cdn-cgi\/access\/certs$/.test(url)) {
      throw new Error(`external fetch blocked: ${url}`);
    }
    const keys = typeof source === 'function' ? source(calls.length, url) : source;
    return new Response(JSON.stringify({ keys }), {
      status: 200,
      headers: { 'content-type': 'application/json' },
    });
  };
  return {
    calls,
    restore() {
      globalThis.fetch = previous;
    },
  };
}

function safeDecode(value) {
  try {
    return decodeURIComponent(value);
  } catch {
    return value;
  }
}

function route(method, pathname) {
  if (pathname === '/api/memos') {
    return { known: true, params: {}, handler: method === 'GET' ? listMemos : null };
  }
  const memo = pathname.match(/^\/api\/memos\/([^/]+)$/);
  if (memo) {
    const handler = method === 'PUT' ? putMemo : method === 'DELETE' ? deleteMemo : null;
    return { known: true, params: { id: safeDecode(memo[1]) }, handler };
  }
  const photo = pathname.match(/^\/api\/attachments\/([^/]+)$/);
  if (photo) {
    const handler = method === 'GET' ? getAttachment : method === 'PUT' ? putAttachment : method === 'DELETE' ? deleteAttachment : null;
    return { known: true, params: { name: safeDecode(photo[1]) }, handler };
  }
  return { known: false, params: {}, handler: null };
}

export async function apiCall(env, options) {
  const method = options.method ?? 'GET';
  const url = new URL(options.path, ORIGIN);
  const headers = new Headers(options.headers || {});
  if (options.token) headers.set('Cf-Access-Jwt-Assertion', options.token);
  if (options.origin) headers.set('Origin', options.origin);
  const init = { method, headers };
  if (options.body != null && method !== 'GET' && method !== 'HEAD') {
    if (options.body instanceof Uint8Array) {
      init.body = options.body;
    } else {
      headers.set('content-type', 'application/json; charset=utf-8');
      init.body = JSON.stringify(options.body);
    }
  }
  const request = new Request(url, init);
  const routed = route(method, url.pathname);
  return gate({
    request,
    env,
    params: routed.params,
    async next() {
      if (!routed.known) return json({ error: 'not_found' }, 404);
      if (!routed.handler) return json({ error: 'method_not_allowed' }, 405);
      return routed.handler({ request, env, params: routed.params });
    },
  });
}

function createClient(options = {}) {
  const env = makeEnv(options.env);
  const key = options.key ?? testKey();
  const jwks = useJwks(options.keys ?? [key.jwk]);
  const token = options.token !== undefined
    ? options.token
    : signJwt(key.privateKey, options.kid ?? key.kid, claimsFor(env, options.claims));
  return {
    env,
    token,
    key,
    jwks,
    call(opts = {}) {
      return apiCall(env, { token, origin: ORIGIN, ...opts });
    },
    restore() {
      jwks.restore();
    },
  };
}

let tail = Promise.resolve();

export function withClient(run, options = {}) {
  const job = tail.then(() => runClient(run, options), () => runClient(run, options));
  tail = job.then(() => undefined, () => undefined);
  return job;
}

async function runClient(run, options) {
  resetAuthCache();
  const client = createClient(options);
  try {
    await run(client);
  } finally {
    client.restore();
    resetAuthCache();
  }
}

export function memo(over = {}) {
  return {
    id: 'm1',
    content: 'hello',
    isFavorite: false,
    createdAt: '2026-12-15T09:00:00.000',
    updatedAt: '2026-12-15T09:00:00.000',
    ...over,
  };
}

export function jpegBytes(size = 32, mark = 0) {
  const bytes = new Uint8Array(size);
  bytes[0] = 0xff;
  bytes[1] = 0xd8;
  bytes[2] = 0xff;
  if (size > 3) bytes[3] = mark;
  return bytes;
}

export function projectRoot() {
  return root;
}

export function silenceConsole() {
  const seen = [];
  const names = ['log', 'info', 'warn', 'error', 'debug'];
  const original = {};
  for (const name of names) {
    original[name] = console[name];
    console[name] = (...args) => {
      seen.push(args.map((item) => String(item)).join(' '));
    };
  }
  return {
    seen,
    restore() {
      for (const name of names) console[name] = original[name];
    },
  };
}
