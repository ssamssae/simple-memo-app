import assert from 'node:assert/strict';
import { readdirSync, readFileSync, statSync } from 'node:fs';
import { join, relative } from 'node:path';
import { test } from 'node:test';
import { projectRoot, withClient } from '../testing/client.js';

function walk(dir) {
  const out = [];
  for (const name of readdirSync(dir)) {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) out.push(...walk(path));
    else out.push(relative(projectRoot(), path).split('\\').join('/'));
  }
  return out.sort();
}

test('api 함수는 미들웨어 폴더 안에만 있다', () => {
  const root = projectRoot();
  assert.deepEqual(walk(join(root, 'functions')), [
    'functions/api/_middleware.js',
    'functions/api/attachments/[name].js',
    'functions/api/memos/[id].js',
    'functions/api/memos/index.js',
  ]);
  assert.deepEqual(walk(join(root, 'public')), ['public/.gitkeep']);
});

test('인증서 요청과 로그 출력은 인증 모듈 밖에 없다', () => {
  const root = projectRoot();
  const files = [...walk(join(root, 'lib')), ...walk(join(root, 'functions'))];
  for (const file of files) {
    const source = readFileSync(join(root, file), 'utf8');
    assert.equal(source.includes('console.'), false, file);
    if (file !== 'lib/auth.js') assert.equal(source.includes('fetch('), false, file);
  }
  const auth = readFileSync(join(root, 'lib/auth.js'), 'utf8');
  assert.match(auth, /cdn-cgi\/access\/certs/);
  const memoSource = readFileSync(join(root, 'lib/memos.js'), 'utf8');
  assert.equal(memoSource.includes('Date.parse'), false);
  assert.equal(memoSource.includes('new Date'), false);
});

test('자리표시 설정에 실제 메일과 id 가 없다', () => {
  const toml = readFileSync(join(projectRoot(), 'wrangler.toml'), 'utf8');
  assert.match(toml, /binding = "DB"/);
  assert.match(toml, /binding = "PHOTOS"/);
  assert.match(toml, /database_id = "REPLACE_ME"/);
  assert.match(toml, /id = "REPLACE_ME"/);
  assert.equal(toml.includes('@'), false);
  const pkg = JSON.parse(readFileSync(join(projectRoot(), 'package.json'), 'utf8'));
  assert.equal(pkg.dependencies, undefined);
  assert.equal(pkg.devDependencies, undefined);
});

test('토큰 없는 /api 요청은 모두 401이다', async () => {
  const paths = [
    ['GET', '/api/memos'],
    ['PUT', '/api/memos/m1'],
    ['DELETE', '/api/memos/m1?baseUpdatedAt=x'],
    ['GET', '/api/attachments/pic.jpg'],
    ['PUT', '/api/attachments/pic.jpg'],
    ['DELETE', '/api/attachments/pic.jpg'],
    ['POST', '/api/memos'],
    ['GET', '/api/unknown'],
  ];
  await withClient(async (client) => {
    for (const [method, path] of paths) {
      const response = await client.call({ token: null, origin: null, method, path });
      assert.equal(response.status, 401, `${method} ${path}`);
    }
    const post = await client.call({ method: 'POST', path: '/api/memos' });
    assert.equal(post.status, 405);
    const missing = await client.call({ method: 'GET', path: '/api/unknown' });
    assert.equal(missing.status, 404);
  });
});
