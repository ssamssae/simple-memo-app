#!/usr/bin/env node
// 아이폰 백업 memos.json 을 D1 memos 표 INSERT 문으로 바꾼다.
// 메모 내용은 stdout·stderr 에 찍지 않는다. 개수만 찍는다.

import { readFileSync, writeFileSync } from 'node:fs';
import { MAX_MEMO_JSON } from '../lib/memos.js';

function usage() {
  console.error('사용: node tools/backup_to_sql.mjs <memos.json 경로> <출력.sql>');
}

function memoOk(memo) {
  if (!memo || typeof memo !== 'object' || Array.isArray(memo)) return false;
  if (typeof memo.id !== 'string' || memo.id.length === 0) return false;
  if (typeof memo.content !== 'string') return false;
  if (typeof memo.isFavorite !== 'boolean') return false;
  if (typeof memo.createdAt !== 'string') return false;
  if (typeof memo.updatedAt !== 'string') return false;
  return true;
}

function sqlQuote(value) {
  return `'${String(value).replaceAll("'", "''")}'`;
}

function hasPhotoNames(memo) {
  if (!Array.isArray(memo.images)) return false;
  return memo.images.some((name) => typeof name === 'string' && name.length > 0);
}

function convert(list) {
  const lines = [];
  const seen = new Set();
  let skipped = 0;
  let photos = 0;
  let sortIndex = 0;

  for (const memo of list) {
    if (!memoOk(memo)) {
      skipped += 1;
      continue;
    }
    // PUT 과 같다. 파싱한 객체를 JSON.stringify 한 글자를 json 칸에 둔다.
    const jsonText = JSON.stringify(memo);
    if (new TextEncoder().encode(jsonText).byteLength > MAX_MEMO_JSON) {
      skipped += 1;
      continue;
    }
    if (seen.has(memo.id)) {
      skipped += 1;
      continue;
    }
    seen.add(memo.id);
    // 빈 서버에 웹 저장이 처음 매기는 값과 같다. web_memo_store.dart _fillSort:
    // 앞뒤 행이 없으면 assigned[at] = k (1부터). 파일 배열 순서가 폰 목록 순서다.
    sortIndex += 1;
    const deletedAt = typeof memo.deletedAt === 'string' ? sqlQuote(memo.deletedAt) : 'NULL';
    lines.push(
      `INSERT OR IGNORE INTO memos (id, json, updated_at, deleted_at, sort_index) VALUES (${sqlQuote(memo.id)}, ${sqlQuote(jsonText)}, ${sqlQuote(memo.updatedAt)}, ${deletedAt}, ${sortIndex});`,
    );
    if (hasPhotoNames(memo)) photos += 1;
  }

  return {
    sql: lines.length === 0 ? '' : `${lines.join('\n')}\n`,
    inserted: lines.length,
    skipped,
    photos,
  };
}

function main(argv) {
  if (argv.length !== 4) {
    usage();
    process.exit(1);
  }
  const inputPath = argv[2];
  const outputPath = argv[3];

  let raw;
  try {
    raw = readFileSync(inputPath, 'utf8');
  } catch {
    console.error('입력 파일을 읽지 못했다');
    process.exit(1);
  }

  let decoded;
  try {
    decoded = JSON.parse(raw);
  } catch {
    console.error('입력 JSON 을 읽지 못했다');
    process.exit(1);
  }
  if (!Array.isArray(decoded)) {
    console.error('입력은 메모 배열이어야 한다');
    process.exit(1);
  }

  const result = convert(decoded);
  try {
    writeFileSync(outputPath, result.sql, 'utf8');
  } catch {
    console.error('출력 파일을 쓰지 못했다');
    process.exit(1);
  }

  console.log(`넣을 ${result.inserted} · 건너뜀 ${result.skipped} · 사진 이름 가진 메모 ${result.photos}`);
}

main(process.argv);
