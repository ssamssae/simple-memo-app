import { useCallback, useEffect, useId, useRef, useState, type ReactNode } from "react";
import { pushLayer } from "../route.ts";

export type ConfirmText = { title: string; description: string; confirm: string };
type Asking = ConfirmText & { answer: (ok: boolean) => void };

// 한 번 더 묻는 창. ask() 는 「취소」·Esc·뒤로 가기면 false, 확인 단추면 true 를 준다. dialog 는 부르는 화면이 그린다.
export function useConfirm(): { ask: (text: ConfirmText) => Promise<boolean>; dialog: ReactNode } {
  const [asking, setAsking] = useState<Asking | null>(null);
  const ask = useCallback((text: ConfirmText) => new Promise<boolean>((resolve) => {
    const opener = document.activeElement;
    let done = false;
    const finish = (ok: boolean) => {
      done = true;
      setAsking(null);
      if (opener instanceof HTMLElement) opener.focus();
      resolve(ok);
    };
    const dropLayer = pushLayer(() => { if (!done) finish(false); });
    setAsking({ ...text, answer: (ok) => { if (!done) { dropLayer(); finish(ok); } } });
  }), []);
  return { ask, dialog: asking ? <ConfirmDialog {...asking} /> : null };
}

// 창 밖을 눌러도 닫지 않는다 — 지우는 일은 두 단추 가운데 하나로만 정한다.
function ConfirmDialog({ title, description, confirm, answer }: Asking) {
  const titleId = useId();
  const textId = useId();
  const cancel = useRef<HTMLButtonElement>(null);
  const ok = useRef<HTMLButtonElement>(null);

  useEffect(() => { cancel.current?.focus(); }, []);
  useEffect(() => {
    // Esc = 취소. Tab 은 창 안 두 단추만 오간다.
    const onKeyDown = (event: KeyboardEvent) => {
      if (event.key === "Escape") { event.preventDefault(); answer(false); }
      if (event.key === "Tab") { event.preventDefault(); (document.activeElement === cancel.current ? ok : cancel).current?.focus(); }
    };
    document.addEventListener("keydown", onKeyDown);
    return () => document.removeEventListener("keydown", onKeyDown);
  }, [answer]);

  return (
    <div className="dialog-back">
      <div className="dialog" role="alertdialog" aria-modal="true" aria-labelledby={titleId} aria-describedby={textId}>
        <h2 id={titleId} className="dialog-title">{title}</h2>
        <p id={textId} className="dialog-text">{description}</p>
        <div className="dialog-buttons">
          <button ref={cancel} type="button" className="mb-btn mb-btn--secondary" onClick={() => answer(false)}>취소</button>
          <button ref={ok} type="button" className="mb-btn mb-btn--primary" onClick={() => answer(true)}>{confirm}</button>
        </div>
      </div>
    </div>
  );
}
