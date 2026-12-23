import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

// 앱인토스에서만 쓸 수 있는 디자인 부품과 토스 서버 그림을 다시 들이지 않는다(T-261223-023). 이 묶음은 테란 스토어 앱에도 들어간다.
const app = fileURLToPath(new URL("..", import.meta.url));
const files = (readdirSync(join(app, "src"), { recursive: true }) as string[]).filter((f) => /\.(tsx?|js|css)$/.test(f)).map((f) => join("src", f));

test("화면 코드에 토스 디자인 부품과 토스 그림 주소가 없다", () => {
  assert.ok(files.length > 10);
  for (const file of [...files, "index.html"]) assert.doesNotMatch(readFileSync(join(app, file), "utf8"), /@toss\/|static\.toss\.im/, file);
});

test("받아 오는 꾸러미에도 없다", () => {
  assert.doesNotMatch(readFileSync(join(app, "package.json"), "utf8"), /@toss\/|@emotion\//);
  assert.doesNotMatch(readFileSync(join(app, "package-lock.json"), "utf8"), /node_modules\/@toss\//);
});

test("화면 스타일은 공용 톤 이름만 쓰고 색을 새로 적지 않는다", () => {
  const css = readFileSync(join(app, "src/styles.css"), "utf8").replace(/\/\*[\s\S]*?\*\//g, "");
  assert.doesNotMatch(css, /#[0-9a-f]{3,8}\b|rgba?\(|hsla?\(/i);
});
