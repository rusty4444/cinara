#!/usr/bin/env bash
# Build Cinara's LG webOS .ipk inside the flutter-webos toolchain container.
#
# usage: scripts/webos/build.sh [--debug|--profile|--release]
#
# Needs the image described in WEBOS.md (`cinara-webos-toolchain:3.47.9-webos26`).
# The repo is copied into the container so the host checkout's build/ and
# .dart_tool/ (made by the stock Flutter SDK) are not mixed with webOS ones.
set -euo pipefail

MODE="${1:---release}"
IMAGE="${CINARA_WEBOS_IMAGE:-cinara-webos-toolchain:3.47.9-webos26}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="$ROOT/build/webos-ipk"
mkdir -p "$OUT"

# Docker on macOS (colima) only shares the home folder by default, so stage
# both the tracked-files copy and the package output under $HOME when the repo
# lives elsewhere. Copy the finished packages back after the container exits.
WORK="$(mktemp -d "${HOME}/.cinara-webos-stage.XXXXXX")"
STAGE="$WORK/src"
CONTAINER_OUT="$WORK/out"
mkdir -p "$STAGE" "$CONTAINER_OUT"
trap 'rm -rf "$WORK"' EXIT
git -C "$ROOT" archive HEAD | tar -x -C "$STAGE"
git -C "$ROOT" diff HEAD --binary | (cd "$STAGE" && git apply --allow-empty 2>/dev/null || true)

# The version LG shows comes from appinfo.json; keep it equal to pubspec.yaml.
VERSION="$(sed -n 's/^version: *\([0-9.]*\).*/\1/p' "$ROOT/pubspec.yaml")"
sed -i.bak "s/\"version\": \"[^\"]*\"/\"version\": \"$VERSION\"/" "$STAGE/webos/meta/appinfo.json"
rm -f "$STAGE/webos/meta/appinfo.json.bak"

docker run --rm --platform linux/amd64 --entrypoint bash \
  -v "$STAGE:/src:ro" -v "$CONTAINER_OUT:/out" "$IMAGE" -lc "
    set -euo pipefail
    cp -R /src /tmp/cinara && cd /tmp/cinara
    flutter-webos pub get
    flutter-webos build webos $MODE \
      --dart-define=WEBOS_BUILD=true --dart-define=SUPPORTER_MODE=unlocked \
      --dart-define=GIT_COMMIT=$(git -C "$ROOT" rev-parse --short HEAD)
    find build -name '*.ipk' -exec cp {} /out/ \;
  "
cp "$CONTAINER_OUT"/*.ipk "$OUT"/
ls -la "$OUT"/*.ipk
