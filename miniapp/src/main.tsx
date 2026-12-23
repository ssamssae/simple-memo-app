import { StrictMode } from "react";
import { createRoot } from "react-dom/client";
import { Migration, NavigationBar, SafeArea, Storage as AitStorage } from "@apps-in-toss/web-framework";
import App from "./App.tsx";
import { ErrorBoundary } from "./components/ErrorBoundary.tsx";
import { MemosProvider } from "./memos-context.tsx";
import { runOriginStorageMigration } from "./origin-migration-core.js";
import type { AsyncKV } from "./store.ts";
import { bindKeyboard, bindSafeBottom } from "./viewport.ts";
import "pretendard/dist/web/variable/pretendardvariable-dynamic-subset.css";
import "./brand/tokens.css";
import "./styles.css";

// 토스 안에서 열렸는지: 미니앱 주소(…apps.tossmini.com)와 토스 웹뷰 다리(ReactNativeWebView).
// 옛 판 T-260913-005 가 아이폰에서 확인한 조건과 같다 — 다리가 있으면 토스 저장소(Storage)를 쓴다.
// 테란 앱에서는 MiniAppHost 가 그 다리다. 거기서는 Storage 가 테란의 저장 칸(mb/memoyo/memos)으로 이어진다(app-in-minusbeta bridge/).
const AIT_HOST = /(^|\.)(?:private-)?apps\.tossmini\.com$/;
const inTossHost = AIT_HOST.test(location.hostname);
const bridges = window as { ReactNativeWebView?: unknown; MiniAppHost?: { postMessage?: unknown } };
const hasBridge = bridges.ReactNativeWebView != null || bridges.MiniAppHost?.postMessage != null;

function localOrNull(): Storage | null {
  try { return window.localStorage; } catch { return null; }
}

const native: AsyncKV | null = hasBridge
  ? { getItem: (key) => AitStorage.getItem(key), setItem: (key, value) => AitStorage.setItem(key, value) }
  : null;

// 옛 판(SDK 2)의 이 앱 localStorage 는 SDK 3 에서 주소(Origin)가 바뀌어 안 보인다 → 옛 주소 저장소에서 메모 칸만 한 번 옮긴다(옛 판과 같은 모듈·같은 표식 키).
async function prepareStorage(): Promise<string | null> {
  if (!inTossHost) return null;
  const local = localOrNull();
  if (!local) return "storage_or_origin_unavailable";
  try {
    const result = await runOriginStorageMigration(() => Migration.getOriginStorage(), local);
    return result.status === "blocked" ? result.reason : null;
  } catch {
    return "storage_or_origin_unavailable";
  }
}

// 토스 내비게이션 바: 밝은 테마 + 뒤로가기 단추(앱 안에는 뒤로가기 단추를 만들지 않는다). 옛 토스앱·개발 환경에서 던져도 그대로 간다.
try { void NavigationBar.setOptions({ theme: "light", withBackButton: true }).catch(() => {}); } catch { /* 그대로 */ }

bindSafeBottom(SafeArea);
bindKeyboard(window);

const blocked = await prepareStorage();
createRoot(document.getElementById("root")!).render(
  <StrictMode>
    <ErrorBoundary>
      <MemosProvider native={native} local={localOrNull()} blocked={blocked}>
        <App />
      </MemosProvider>
    </ErrorBoundary>
  </StrictMode>,
);
