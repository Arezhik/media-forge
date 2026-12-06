#!/usr/bin/env bash
# Build vendored mkclean 0.9.0 on Linux with LZO off. Prints the binary path.
# From Apps/CueFlux: ./scripts/build-mkclean-linux.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/Vendor/mkclean-0.9.0"
BUILD="${MKCLEAN_BUILD_DIR:-$ROOT/build/mkclean}"

cmake -S "$SRC" -B "$BUILD" -DCONFIG_LZO1X=OFF
cmake --build "$BUILD" --target mkclean

BIN="$BUILD/mkclean/mkclean"
if [ ! -x "$BIN" ]; then
  BIN="$(find "$BUILD" -type f -name mkclean -perm -111 | head -1)"
fi
test -n "${BIN}"
test -x "${BIN}"
echo "$BIN"
