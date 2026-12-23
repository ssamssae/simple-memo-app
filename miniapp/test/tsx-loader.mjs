// 시험에서 .tsx 화면 파일을 바로 불러오게 한다(노드는 .ts 만 읽는다).
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { transform } from "esbuild";

export async function load(url, context, nextLoad) {
  if (!url.startsWith("file:") || !url.split("?")[0].endsWith(".tsx")) return nextLoad(url, context);
  const compiled = await transform(readFileSync(fileURLToPath(url), "utf8"), { loader: "tsx", format: "esm", jsx: "automatic", target: "es2022" });
  return { format: "module", source: compiled.code, shortCircuit: true };
}
