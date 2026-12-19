#!/usr/bin/env bash
# Build Cinara's LG webOS .ipk inside the flutter-webos toolchain container.
#
# usage: scripts/webos/build.sh [--debug|--profile|--release]
#
# Needs the image described in WEBOS.md (`cinara-webos-toolchain:11.2.0`).
# The repo is copied into the container so the host checkout's build/ and
# .dart_tool/ (made by the stock Flutter SDK) are not mixed with webOS ones.
set -euo pipefail

MODE="${1:---release}"
IMAGE="${CINARA_WEBOS_IMAGE:-cinara-webos-toolchain:11.2.0}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="$ROOT/build/webos-ipk"
mkdir -p "$OUT"

# Docker on macOS (colima) only shares the home folder by default, so stage
# a tracked-files copy under $HOME when the repo lives elsewhere.
STAGE="$(mktemp -d "${HOME}/.cinara-webos-stage.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT
git -C "$ROOT" archive HEAD | tar -x -C "$STAGE"
git -C "$ROOT" diff HEAD --binary | (cd "$STAGE" && git apply --allow-empty 2>/dev/null || true)

docker run --rm --platform linux/amd64 --entrypoint bash \
  -v "$STAGE:/src:ro" -v "$OUT:/out" "$IMAGE" -lc "
    set -euo pipefail
    cp -R /src /tmp/cinara && cd /tmp/cinara
    flutter-webos pub get
    flutter-webos build webos $MODE \
      --dart-define=WEBOS_BUILD=true --dart-define=SUPPORTER_MODE=unlocked \
      --dart-define=GIT_COMMIT=$(git -C "$ROOT" rev-parse --short HEAD)
    find build -name '*.ipk' -exec cp {} /out/ \;
  "
ls -la "$OUT"/*.ipk
