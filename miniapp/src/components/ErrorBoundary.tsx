import { Component, type ReactNode } from "react";
import { ERRORS } from "../copy.ts";

// 최상위 오류 경계 — 결제 흐름 중 그리다 던져도 빈 화면이 되지 않게 한다(렌더 오류만 잡는다. 결제·서버 호출 오류는 각 화면이 문구로 처리한다).
// 던진 오류만 콘솔에 남긴다(화면 상태·입력값은 남기지 않는다).
export class ErrorBoundary extends Component<{ children: ReactNode }, { failed: boolean }> {
  state = { failed: false };

  static getDerivedStateFromError(): { failed: boolean } {
    return { failed: true };
  }

  componentDidCatch(error: unknown): void {
    console.error(error);
  }

  render(): ReactNode {
    if (!this.state.failed) return this.props.children;
    return (
      <main className="mb-shell page">
        <p role="alert">{ERRORS.render}</p>
      </main>
    );
  }
}
