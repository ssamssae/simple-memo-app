// 즐겨찾기 별. 켜짐 = 채운 별(강조 색), 꺼짐 = 테두리만 있는 별.
export function Star({ on }: { on: boolean }) {
  return (
    <svg width="24" height="24" viewBox="0 0 24 24" aria-hidden="true" className={on ? "star star--on" : "star"}>
      <path d="M12 3.2l2.6 5.5 6 .8-4.4 4.1 1.1 6-5.3-2.9-5.3 2.9 1.1-6L3.4 9.5l6-.8z" />
    </svg>
  );
}
