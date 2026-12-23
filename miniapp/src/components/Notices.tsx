import { useEffect, useState } from "react";
import { useMemos, type Notice } from "../memos-context.tsx";

const SHOW_MS = 3000;
const SHOW_WITH_UNDO_MS = 5000;

// 화면 아래 알림(되돌리기 단추 포함). 앱 맨 위에 있어서 화면이 바뀌어도 남는다. 새 알림이 오면 앞 알림을 바꾼다.
export function Notices() {
  const { notice } = useMemos();
  const [shown, setShown] = useState<Notice | null>(null);
  useEffect(() => {
    if (!notice) return;
    setShown(notice);
    const timer = setTimeout(() => setShown(null), notice.undo ? SHOW_WITH_UNDO_MS : SHOW_MS);
    return () => clearTimeout(timer);
  }, [notice]);
  const undo = shown?.undo;
  return (
    <div role="status">
      {shown ? (
        <div key={shown.id} className="mb-toast notice">
          <span>{shown.text}</span>
          {undo ? <button type="button" className="notice-undo" onClick={() => { setShown(null); undo(); }}>되돌리기</button> : null}
        </div>
      ) : null}
    </div>
  );
}
