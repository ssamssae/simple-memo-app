import { colors } from "@toss/tds-colors";
import { BRAND_PRIMARY } from "../brand.ts";

// 즐겨찾기 별. 켜짐 = 대표 색, 꺼짐 = 옅은 회색(grey200).
export function Star({ on }: { on: boolean }) {
  return (
    <svg width="24" height="24" viewBox="0 0 24 24" aria-hidden="true">
      <path d="M12 3.2l2.6 5.5 6 .8-4.4 4.1 1.1 6-5.3-2.9-5.3 2.9 1.1-6L3.4 9.5l6-.8z" fill={on ? BRAND_PRIMARY : colors.grey200} />
    </svg>
  );
}
