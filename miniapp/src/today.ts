import { useSyncExternalStore } from "react";

const CHECK_MS = 10_000;

function startOfToday(): number {
  const now = new Date();
  return new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
}

// 앱 웹뷰는 돌아왔다는 알림을 빠뜨리기도 하고, 폰이 자는 동안에는 자정에 맞춘 타이머도 늦는다.
// 그래서 하나에 기대지 않고 세 알림과 10초마다 날을 본다.
function subscribeDay(check: () => void): () => void {
  const timer = setInterval(check, CHECK_MS);
  document.addEventListener("visibilitychange", check);
  window.addEventListener("focus", check);
  window.addEventListener("pageshow", check);
  return () => {
    clearInterval(timer);
    document.removeEventListener("visibilitychange", check);
    window.removeEventListener("focus", check);
    window.removeEventListener("pageshow", check);
  };
}

// 오늘. 켜 둔 채 날이 바뀌면 이 값을 쓰는 화면만 다시 그린다. 같은 날이면 다시 그리지 않는다(T-261226-106).
export function useToday(): Date {
  return new Date(useSyncExternalStore(subscribeDay, startOfToday));
}
