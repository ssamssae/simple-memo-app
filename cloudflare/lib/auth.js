import { json, sameOrigin } from './http.js';

const HOUR_MS = 60 * 60 * 1000;
const HOST = /^[A-Za-z0-9.-]+$/;

const cache = {
  domain: '',
  keys: null,
  fetchedAt: 0,
};

export function resetAuthCache() {
  cache.domain = '';
  cache.keys = null;
  cache.fetchedAt = 0;
}

export function expireAuthCache() {
  cache.fetchedAt = Date.now() - HOUR_MS - 1000;
}

function envReady(env) {
  if (!env || typeof env !== 'object') return false;
  for (const name of ['ACCESS_TEAM_DOMAIN', 'ACCESS_AUD', 'ALLOWED_EMAIL']) {
    if (typeof env[name] !== 'string' || env[name].length === 0) return false;
  }
  const domain = env.ACCESS_TEAM_DOMAIN;
  if (!HOST.test(domain) || domain.startsWith('.') || domain.endsWith('.') || domain.includes('..')) {
    return false;
  }
  if (env.DB == null || env.PHOTOS == null) return false;
  return true;
}

function b64urlToBytes(input) {
  if (typeof input !== 'string' || input.length === 0 || !/^[A-Za-z0-9_-]+$/.test(input)) {
    throw new Error('bad encoding');
  }
  const pad = '='.repeat((4 - (input.length % 4)) % 4);
  const b64 = input.replace(/-/g, '+').replace(/_/g, '/') + pad;
  const bin = atob(b64);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i += 1) out[i] = bin.charCodeAt(i);
  return out;
}

function decodeJson(part) {
  try {
    return JSON.parse(new TextDecoder().decode(b64urlToBytes(part)));
  } catch {
    return null;
  }
}

function findKey(keys, kid) {
  if (!Array.isArray(keys)) return null;
  return keys.find((key) => (
    key
    && key.kty === 'RSA'
    && key.kid === kid
    && typeof key.n === 'string'
    && typeof key.e === 'string'
  )) ?? null;
}

async function loadKeys(domain, force) {
  const now = Date.now();
  const fresh = cache.domain === domain && cache.keys && now - cache.fetchedAt < HOUR_MS;
  if (!force && fresh) return cache.keys;
  const response = await fetch(`https://${domain}/cdn-cgi/access/certs`, {
    method: 'GET',
    cache: 'no-store',
  });
  if (!response.ok) throw new Error('jwks unavailable');
  const body = await response.json();
  if (!body || !Array.isArray(body.keys)) throw new Error('jwks unavailable');
  cache.domain = domain;
  cache.keys = body.keys;
  cache.fetchedAt = now;
  return cache.keys;
}

function audienceOk(aud, expected) {
  if (typeof aud === 'string') return aud === expected;
  if (Array.isArray(aud)) return aud.some((item) => item === expected);
  return false;
}

async function verifyRs256(parts, jwk) {
  try {
    const key = await crypto.subtle.importKey(
      'jwk',
      { kty: 'RSA', n: jwk.n, e: jwk.e },
      { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
      false,
      ['verify'],
    );
    const data = new TextEncoder().encode(`${parts[0]}.${parts[1]}`);
    const signature = b64urlToBytes(parts[2]);
    return crypto.subtle.verify('RSASSA-PKCS1-v1_5', key, signature, data);
  } catch {
    return false;
  }
}

async function verifyAccessJwt(token, env) {
  const parts = typeof token === 'string' ? token.split('.') : [];
  if (parts.length !== 3) return 'unauthorized';
  const header = decodeJson(parts[0]);
  const payload = decodeJson(parts[1]);
  if (!header || typeof header !== 'object' || Array.isArray(header)) return 'unauthorized';
  if (!payload || typeof payload !== 'object' || Array.isArray(payload)) return 'unauthorized';
  if (header.alg !== 'RS256' || header.crit != null) return 'unauthorized';
  if (typeof header.kid !== 'string' || header.kid.length === 0) return 'unauthorized';

  let keys = await loadKeys(env.ACCESS_TEAM_DOMAIN, false);
  let jwk = findKey(keys, header.kid);
  if (!jwk) {
    keys = await loadKeys(env.ACCESS_TEAM_DOMAIN, true);
    jwk = findKey(keys, header.kid);
  }
  if (!jwk) return 'unauthorized';
  if (!await verifyRs256(parts, jwk)) return 'unauthorized';

  if (payload.iss !== `https://${env.ACCESS_TEAM_DOMAIN}`) return 'unauthorized';
  if (!audienceOk(payload.aud, env.ACCESS_AUD)) return 'unauthorized';
  const now = Math.floor(Date.now() / 1000);
  if (typeof payload.exp !== 'number' || !Number.isFinite(payload.exp) || now >= payload.exp) {
    return 'unauthorized';
  }
  if (typeof payload.nbf !== 'number' || !Number.isFinite(payload.nbf) || now < payload.nbf) {
    return 'unauthorized';
  }
  if (typeof payload.email !== 'string') return 'forbidden';
  if (payload.email.toLowerCase() !== env.ALLOWED_EMAIL.toLowerCase()) return 'forbidden';
  return 'ok';
}

export async function authorize(request, env) {
  if (!envReady(env)) return json({ error: 'unavailable' }, 503);
  const token = request.headers.get('Cf-Access-Jwt-Assertion');
  if (token == null || token.length === 0) return json({ error: 'unauthorized' }, 401);
  try {
    const verdict = await verifyAccessJwt(token, env);
    if (verdict === 'forbidden') return json({ error: 'forbidden' }, 403);
    if (verdict !== 'ok') return json({ error: 'unauthorized' }, 401);
  } catch {
    return json({ error: 'unauthorized' }, 401);
  }
  if ((request.method === 'PUT' || request.method === 'DELETE') && !sameOrigin(request)) {
    return json({ error: 'forbidden' }, 403);
  }
  return null;
}
