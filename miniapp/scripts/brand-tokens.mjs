// 공용 톤 고정본(src/brand/tokens.css) 지킴 스크립트 — 값은 건드리지 않고, 통째 사본이 기록대로인지만 본다.
//   node scripts/brand-tokens.mjs --check   tokens.css 의 sha256 이 SOURCE.md 기록과 같은지 본다(손으로 고치면 실패). npm run build 맨 앞에서 돈다.
//   node scripts/brand-tokens.mjs --sync    회사 저장소를 fetch 해 origin/main 의 원본을 그대로 받고 tokens.css 와 SOURCE.md 기록을 갱신한다.
//                                           회사 저장소는 fetch 만 한다(고치지 않는다). 위치는 ~/kangdaejong-com, 다르면 KANGDAEJONG_COM_DIR.
import { createHash } from "node:crypto";
import { spawnSync } from "node:child_process";
import { readFileSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

const BRAND_DIR = fileURLToPath(new URL("../src/brand/", import.meta.url));
const TOKENS = join(BRAND_DIR, "tokens.css");
const SOURCE = join(BRAND_DIR, "SOURCE.md");
const ORIGIN_FILE = "public/brand/current/tokens.css";
// SOURCE.md 의 기록 줄: 줄 앞 이름표로 찾는다. 줄마다 정확히 하나여야 한다.
const LABEL = {
  commit: "- 마지막 변경 커밋:",
  head: "- 가져온 때 origin/main 끝:",
  sha: "- sha256:",
  day: "- 가져온 날:",
};

function fail(message, code = 1) {
  console.error(`brand-tokens: ${message}`);
  process.exit(code);
}

const sha256 = (bytes) => createHash("sha256").update(bytes).digest("hex");

// 앱인토스 반려 점검표: 라이트 모드만. 원본에 다크 규칙이 다시 들어오면 받지도 빌드하지도 않는다(회사 brand-tokens.mjs 와 같은 지킴).
// color-scheme: only light 와 data-theme="light" 는 감싸지 않은 @media (prefers-color-scheme: dark) 블록을 막지 못한다.
const DARK_RULE = /prefers-color-scheme\s*:\s*dark|data-theme\s*=\s*["']?dark/i;
function lightOnly(text, where) {
  if (DARK_RULE.test(text.replace(/\/\*[\s\S]*?\*\//g, ""))) fail(`${where} 에 다크 규칙이 있다 — 앱은 라이트 모드만 낸다(앱인토스 반려 점검표). 회사 원본을 먼저 확인한다.`);
}

function lineIndex(lines, label) {
  const found = lines.flatMap((line, index) => (line.startsWith(label) ? [index] : []));
  if (found.length !== 1) fail(`SOURCE.md 에 "${label}" 줄이 정확히 하나여야 한다(지금 ${found.length}개)`);
  return found[0];
}

function read(path, encoding) {
  try {
    return readFileSync(path, encoding);
  } catch (error) {
    return fail(`${path} 를 읽지 못했다: ${error.message}`);
  }
}

function check() {
  const lines = read(SOURCE, "utf8").split("\n");
  const recorded = lines[lineIndex(lines, LABEL.sha)].slice(LABEL.sha.length).trim();
  if (!/^[0-9a-f]{64}$/.test(recorded)) fail("SOURCE.md 의 sha256 값이 64자리 16진수가 아니다");
  const tokens = read(TOKENS);
  const actual = sha256(tokens);
  if (actual !== recorded) {
    fail(`src/brand/tokens.css 의 sha256(${actual})이 SOURCE.md 기록(${recorded})과 다르다. 손으로 고치지 말고 npm run brand:sync 로 원본을 다시 받는다.`);
  }
  lightOnly(tokens.toString("utf8"), "src/brand/tokens.css");
  console.log(`brand:check 통과 — tokens.css sha256 ${actual}`);
}

function sync() {
  const repo = process.env.KANGDAEJONG_COM_DIR ?? join(homedir(), "kangdaejong-com");
  const git = (...args) => {
    const result = spawnSync("git", ["-C", repo, ...args], { encoding: "buffer", maxBuffer: 16 * 1024 * 1024 });
    if (result.error) fail(`git 을 실행하지 못했다(${repo}): ${result.error.message}`);
    if (result.status !== 0) fail(`git ${args.join(" ")} 실패(${repo}): ${result.stderr.toString().trim()}`);
    return result.stdout;
  };
  git("fetch", "-q", "origin");
  const bytes = git("show", `origin/main:${ORIGIN_FILE}`);
  const commit = git("log", "-1", "--format=%H", "origin/main", "--", ORIGIN_FILE).toString().trim();
  const head = git("rev-parse", "origin/main").toString().trim();
  if (bytes.length === 0) fail(`origin/main:${ORIGIN_FILE} 가 비어 있다`);
  if (!/^[0-9a-f]{40}$/.test(commit) || !/^[0-9a-f]{40}$/.test(head)) fail("원본 커밋을 읽지 못했다");
  lightOnly(bytes.toString("utf8"), `origin/main:${ORIGIN_FILE}`);

  const lines = read(SOURCE, "utf8").split("\n");
  const day = new Date().toLocaleDateString("sv-SE", { timeZone: "Asia/Seoul" });
  const record = { commit, head, sha: sha256(bytes), day };
  for (const [key, value] of Object.entries(record)) lines[lineIndex(lines, LABEL[key])] = `${LABEL[key]} ${value}`;
  writeFileSync(TOKENS, bytes);
  writeFileSync(SOURCE, lines.join("\n"));
  console.log(`brand:sync 완료 — ${ORIGIN_FILE} 마지막 변경 ${commit.slice(0, 7)}, sha256 ${record.sha}`);
}

const mode = process.argv[2];
if (mode === "--check") check();
else if (mode === "--sync") sync();
else fail("사용법: node scripts/brand-tokens.mjs --check | --sync", 2);
