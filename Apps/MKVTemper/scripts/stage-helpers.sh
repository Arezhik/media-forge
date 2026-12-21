#!/bin/bash
# Copy mkvalidator, mkclean, and MKVToolNix.app into the built app's Contents/Helpers.
# Skips with exit 0 when the tools directory is absent, so a local Debug build
# still succeeds. Set MKVTEMPER_REQUIRE_HELPERS=1 to fail if the directory or any
# helper is missing.

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEFAULT_TOOLS_DIR="$ROOT/.build/tools"

if [ -n "${MKVTEMPER_TOOLS_DIR:-}" ]; then
  TOOLS_DIR="$MKVTEMPER_TOOLS_DIR"
elif [ -d "$DEFAULT_TOOLS_DIR" ]; then
  TOOLS_DIR="$DEFAULT_TOOLS_DIR"
else
  if [ "${MKVTEMPER_REQUIRE_HELPERS:-}" = "1" ]; then
    echo "stage-helpers: tools directory not found (MKVTEMPER_TOOLS_DIR or $DEFAULT_TOOLS_DIR)" >&2
    exit 1
  fi
  echo "stage-helpers: tools directory absent; skipping helper staging"
  exit 0
fi

if [ ! -d "$TOOLS_DIR" ]; then
  if [ "${MKVTEMPER_REQUIRE_HELPERS:-}" = "1" ]; then
    echo "stage-helpers: tools directory not found: $TOOLS_DIR" >&2
    exit 1
  fi
  echo "stage-helpers: tools directory absent; skipping helper staging"
  exit 0
fi

if [ -n "${BUILT_PRODUCTS_DIR:-}" ] && [ -n "${CONTENTS_FOLDER_PATH:-}" ]; then
  DEST="${BUILT_PRODUCTS_DIR}/${CONTENTS_FOLDER_PATH}/Helpers"
elif [ -n "${TARGET_BUILD_DIR:-}" ] && [ -n "${WRAPPER_NAME:-}" ]; then
  DEST="${TARGET_BUILD_DIR}/${WRAPPER_NAME}/Contents/Helpers"
else
  if [ "${MKVTEMPER_REQUIRE_HELPERS:-}" = "1" ]; then
    echo "stage-helpers: BUILT_PRODUCTS_DIR is unset; cannot stage helpers" >&2
    exit 1
  fi
  echo "stage-helpers: not inside an app build; skipping helper staging"
  exit 0
fi

helpers="mkvalidator mkclean MKVToolNix.app"
missing=0
for name in $helpers; do
  if [ ! -e "$TOOLS_DIR/$name" ]; then
    echo "stage-helpers: missing $name in $TOOLS_DIR" >&2
    missing=1
  fi
done
if [ "$missing" -ne 0 ]; then
  if [ "${MKVTEMPER_REQUIRE_HELPERS:-}" = "1" ]; then
    echo "stage-helpers: refusing to stage because a helper is missing" >&2
    exit 1
  fi
  echo "stage-helpers: one or more helpers missing; skipping helper staging"
  exit 0
fi

stage_item() {
  local name="$1"
  local src="$TOOLS_DIR/$name"
  local dest="$DEST/$name"
  rm -rf "$dest"
  if command -v ditto >/dev/null 2>&1; then
    # ditto keeps symlinks, frameworks, and resource forks inside MKVToolNix.app.
    ditto "$src" "$dest"
  else
    cp -R "$src" "$DEST/"
  fi
}

mkdir -p "$DEST"
for name in $helpers; do
  stage_item "$name"
done

chmod +x "$DEST/mkvalidator" "$DEST/mkclean" "$DEST/MKVToolNix.app/Contents/MacOS/mkvmerge"
if command -v xattr >/dev/null 2>&1; then
  xattr -dr com.apple.quarantine "$DEST" || true
fi

echo "stage-helpers: staged mkvalidator, mkclean, and MKVToolNix.app into $DEST"
