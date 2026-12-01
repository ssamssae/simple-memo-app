// origin-migration-core.js 의 타입 — 옛 플러터 래퍼(T-260913-005, PR143 브랜치)에서 그대로 가져온 검증된 모듈이다.
export type OriginMigrationResult =
  | { status: "already_complete"; writes: [] }
  | { status: "complete"; written: string[] }
  | { status: "local_development" }
  | { status: "blocked"; reason: string; [k: string]: unknown };
export const MIGRATION_MARKER_KEY: string;
export const OWNED_STORAGE_KEYS: readonly string[];
export function parseMemoPayload(raw: unknown): Array<Record<string, unknown>> | null;
export function runOriginStorageMigration(
  getDumps: () => Promise<unknown>,
  storage: Storage,
  milliseconds?: number,
): Promise<OriginMigrationResult>;
