#!/usr/bin/env bash
# 저장소 루트에서 웹 화면을 빌드하고 cloudflare/public/ 에 넣는다.
# public/.gitkeep 은 남긴다. 이 스크립트는 배포하지 않는다.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
PUBLIC="$ROOT/cloudflare/public"

cd "$ROOT"
flutter build web --release

mkdir -p "$PUBLIC"

# 이전 빌드 산출물만 지운다. .gitkeep 은 유지한다.
shopt -s dotglob nullglob
for path in "$PUBLIC"/* "$PUBLIC"/.[!.]* "$PUBLIC"/..?*; do
  [ -e "$path" ] || [ -L "$path" ] || continue
  base="$(basename "$path")"
  if [ "$base" = ".gitkeep" ]; then
    continue
  fi
  rm -rf "$path"
done

cp -a "$ROOT/build/web/." "$PUBLIC/"

if [ ! -f "$PUBLIC/.gitkeep" ]; then
  : > "$PUBLIC/.gitkeep"
fi
