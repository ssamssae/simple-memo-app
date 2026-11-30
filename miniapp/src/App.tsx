import { useEffect, useLayoutEffect, useSyncExternalStore, type ReactNode } from "react";
import { Button, Loader, Paragraph, useWebToast } from "@toss/tds-mobile";
import { colors } from "@toss/tds-colors";
import { ErrorBoundary } from "./components/ErrorBoundary.tsx";
import { useMemos } from "./memos-context.tsx";
import { parseRoute, type Route } from "./route.ts";
import { EditScreen } from "./screens/Edit.tsx";
import { ListScreen } from "./screens/List.tsx";
import { TrashScreen } from "./screens/Trash.tsx";
import type { MemoRecord } from "./memo.ts";

function subscribeHash(onChange: () => void): () => void {
  window.addEventListener("hashchange", onChange);
  return () => window.removeEventListener("hashchange", onChange);
}
const currentHash = (): string => location.hash;

function screen(route: Route, memos: MemoRecord[]): ReactNode {
  switch (route.name) {
    case "list": return <ListScreen memos={memos} />;
    case "new": return <EditScreen memos={memos} id={null} />;
    case "memo": return <EditScreen memos={memos} id={route.id} />;
    case "trash": return <TrashScreen memos={memos} />;
  }
}

// 읽기 실패 문구. 저장 데이터가 서로 다르거나 깨졌으면 지우지 말라고 먼저 말한다(옛 판 문구와 같은 뜻).
function failedText(reason: string): string {
  if (["validation_or_conflict", "invalid_marker", "write_race", "native_broken", "local_broken"].includes(reason)) {
    return "저장된 메모를 읽지 못했어요. 메모를 지키려고 화면을 멈췄어요. 앱 데이터를 지우지 말고 문의해 주세요.";
  }
  return "메모를 불러오지 못했어요. 잠시 뒤 다시 열어 주세요.";
}

// 화면 아래 알림(되돌리기 단추 포함). 앱 맨 위에 있어서 화면이 바뀌어도 남는다.
function Notices() {
  const { notice } = useMemos();
  const { openToast } = useWebToast();
  useEffect(() => {
    if (!notice) return;
    openToast(notice.text, { higherThanCTA: true, ...(notice.undo ? { button: { text: "되돌리기", onClick: notice.undo } } : {}) });
  }, [notice]); // eslint-disable-line react-hooks/exhaustive-deps
  return null;
}

export default function App() {
  const { state, reload } = useMemos();
  const hash = useSyncExternalStore(subscribeHash, currentHash);
  const route = parseRoute(hash);
  useLayoutEffect(() => { window.scrollTo(0, 0); }, [hash]);

  let body: ReactNode;
  if (state.status === "loading") {
    body = <div className="state-center"><Loader /></div>;
  } else if (state.status === "failed") {
    body = (
      <div className="state-center" role="alert">
        <Paragraph typography="t5" color={colors.grey700} textAlign="center">{failedText(state.reason)}</Paragraph>
        <Button size="medium" variant="weak" onClick={reload}>다시 불러오기</Button>
      </div>
    );
  } else {
    // 쓰기 화면은 #/new → 저장 뒤에도 같은 화면이라 key 를 화면 이름 + id 로 둔다.
    const key = route.name === "memo" ? `memo-${route.id}` : route.name;
    body = <ErrorBoundary key={key}>{screen(route, state.memos)}</ErrorBoundary>;
  }
  return (
    <>
      <main className="screen">{body}</main>
      <Notices />
    </>
  );
}
