#!/usr/bin/env bash
# Build the MKVTemper Phase 0 macOS tool bundle.
#
# Usage: ./Apps/MKVTemper/scripts/build-tools.sh [OUT_DIR]
# Default OUT_DIR is Apps/MKVTemper/.build/tools.
#
# Universal mkvalidator comes from Apps/MKVTemper/Vendor/mkvalidator (stock
# unbuffered snapshot). Universal mkclean 0.9.0 comes from the read-only tree
# Apps/CueFlux/Vendor/mkclean-0.9.0. Official macOS arm64 mkvmerge 104.0 is
# taken from the MKVToolNix DMG and staged as the original .app. A flat
# copy aborts on launch: Qt and dyld resolve libs and plugins relative to
# Contents/MacOS.
#
# 10.14 x86_64 mkvmerge is deferred to Phase 4 (#170/#171).
set -euo pipefail

if [ "$#" -gt 1 ]; then
  echo "usage: $0 [OUT_DIR]" >&2
  exit 1
fi

if [ "$(uname -s)" != "Darwin" ]; then
  echo "build-tools: macOS binaries must be built on Darwin" >&2
  exit 1
fi

if ! command -v cmake >/dev/null 2>&1; then
  echo "build-tools: cmake is not on PATH" >&2
  exit 1
fi

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REPO="$(cd "$ROOT/../.." && pwd)"
OUT_DIR="${1:-$ROOT/.build/tools}"
MKVALIDATOR_SRC="$ROOT/Vendor/mkvalidator"
MKCLEAN_SRC="$REPO/Apps/CueFlux/Vendor/mkclean-0.9.0"
DMG_URL="https://mkvtoolnix.download/macos/releases/104.0/MKVToolNix-104.0-1-arm64.dmg"
DMG_SHA="ce35092310e8f51a0cc0a1b5ba52fe2ca8fea8af4a8c0e4cf9f07bb70ecd3bd5"

if [ ! -f "$ROOT/ThirdPartyNotices.txt" ]; then
  echo "build-tools: missing $ROOT/ThirdPartyNotices.txt" >&2
  exit 1
fi
if [ ! -d "$MKVALIDATOR_SRC" ] || [ ! -d "$MKCLEAN_SRC" ]; then
  echo "build-tools: missing mkvalidator or mkclean sources" >&2
  exit 1
fi

mkdir -p "$OUT_DIR"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/mkvtemper-tools.XXXXXX")"
MNT=""

cleanup() {
  set +e
  if [ -n "$MNT" ]; then
    hdiutil detach "$MNT" >/dev/null 2>&1 || hdiutil detach -force "$MNT" >/dev/null 2>&1
  fi
  if [ -n "${WORK:-}" ] && [ -d "$WORK" ]; then
    rm -rf "$WORK"
  fi
}
trap cleanup EXIT

# Vendored mkvalidator sets CMAKE_OSX_DEPLOYMENT_TARGET to 10.11 after
# project(). That overrides -D and the MACOSX_DEPLOYMENT_TARGET environment
# variable, and CMake puts -mmacosx-version-min=10.11 on both the compile
# and link lines. CMAKE_<LANG>_COMPILER_LAUNCHER wraps compilation only.
# The Mach-O min version (LC_VERSION_MIN_MACOSX / LC_BUILD_VERSION) is
# written by the link, which CMake drives with the C/C++ compiler, so the
# same launcher must also be CMAKE_<LANG>_LINKER_LAUNCHER (CMake 3.21+,
# Makefile and Ninja). It strips the vendored version min and appends the
# slice minos: 10.14 for x86_64, 11.0 for arm64.
write_launcher() {
  local path="$1"
  local minos="$2"
  cat >"$path" <<EOF
#!/bin/bash
minos="$minos"
export MACOSX_DEPLOYMENT_TARGET="\$minos"
args=()
skip_next=0
for arg in "\$@"; do
  if [ "\$skip_next" -eq 1 ]; then
    skip_next=0
    continue
  fi
  case "\$arg" in
    -mmacosx-version-min|-mmacos-version-min)
      skip_next=1
      ;;
    -mmacosx-version-min=*|-mmacos-version-min=*)
      ;;
    *)
      case "\$arg" in
        *apple-macos*)
          arg="\$(printf '%s' "\$arg" | sed -E "s/apple-macosx?[0-9][0-9.]*/apple-macos\${minos}/")"
          ;;
      esac
      args+=("\$arg")
      ;;
  esac
done
args+=("-mmacosx-version-min=\${minos}")
exec "\${args[@]}"
EOF
  chmod +x "$path"
}

find_tool() {
  local builddir="$1"
  local name="$2"
  local candidate found
  for candidate in \
    "$builddir/$name/pkg_bin/$name" \
    "$builddir/$name/pkg_bin/Release/$name" \
    "$builddir/$name/$name" \
    "$builddir/$name/Release/$name" \
    "$builddir/Release/$name"
  do
    if [ -f "$candidate" ] && [ -x "$candidate" ]; then
      printf '%s\n' "$candidate"
      return 0
    fi
  done
  found="$(find "$builddir" -type f -name "$name" -perm -111 ! -path '*/CMakeFiles/*' | head -1)"
  if [ -n "$found" ]; then
    printf '%s\n' "$found"
    return 0
  fi
  echo "build-tools: did not find $name under $builddir" >&2
  exit 1
}

build_slice() {
  local src="$1"
  local arch="$2"
  local minos="$3"
  local builddir="$4"
  local target="$5"
  shift 5
  local launcher="$WORK/launcher-${target}-${arch}.sh"
  write_launcher "$launcher" "$minos"
  echo "build-tools: configure $target arch=$arch minos=$minos"
  MACOSX_DEPLOYMENT_TARGET="$minos" cmake -S "$src" -B "$builddir" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
    -DCMAKE_OSX_DEPLOYMENT_TARGET="$minos" \
    -DCMAKE_OSX_ARCHITECTURES="$arch" \
    -DCMAKE_C_COMPILER_LAUNCHER="$launcher" \
    -DCMAKE_CXX_COMPILER_LAUNCHER="$launcher" \
    -DCMAKE_C_LINKER_LAUNCHER="$launcher" \
    -DCMAKE_CXX_LINKER_LAUNCHER="$launcher" \
    "$@"
  echo "build-tools: build $target arch=$arch"
  cmake --build "$builddir" --config Release --target "$target" --parallel
}

require_archs() {
  local bin="$1"
  shift
  local archs arch
  archs="$(lipo -archs "$bin")"
  echo "build-tools: lipo -archs $(basename "$bin"): $archs"
  for arch in "$@"; do
    if ! printf '%s\n' "$archs" | grep -q -w "$arch"; then
      echo "build-tools: $bin has architectures [$archs], missing $arch" >&2
      exit 1
    fi
  done
}

require_minos_10_14() {
  local bin="$1"
  local show
  show="$(vtool -show-build -arch x86_64 "$bin")"
  echo "build-tools: vtool -show-build -arch x86_64 $(basename "$bin")"
  printf '%s\n' "$show"
  if ! printf '%s\n' "$show" | grep -E -q '(minos|version) 10\.14'; then
    echo "build-tools: $bin x86_64 deployment target is not 10.14" >&2
    exit 1
  fi
}

# mkvalidator and mkclean print their version on stderr and may exit non-zero
# for --version. Success is "the output contains the tool name".
require_mentions() {
  local bin="$1"
  local needle="$2"
  local out
  set +e
  out="$("$bin" --version 2>&1)"
  set -e
  if ! printf '%s\n' "$out" | grep -q "$needle"; then
    set +e
    out="$("$bin" --help 2>&1)"
    set -e
    if ! printf '%s\n' "$out" | grep -q "$needle"; then
      echo "build-tools: $bin output did not contain '$needle'" >&2
      printf '%s\n' "$out" >&2
      exit 1
    fi
  fi
  echo "build-tools: $(basename "$bin") reports $needle"
}

# mkvmerge --version is captured in a command substitution. Under set -e a
# SIGABRT (exit 134) leaves the script before that output is shown.
diagnose_mkvmerge() {
  local bin="$1"
  local status="$2"
  local out="$3"
  local real_bin link lib
  echo "build-tools: mkvmerge --version failed (exit ${status})" >&2
  printf '%s\n' "$out" >&2
  real_bin="$bin"
  if [ -L "$bin" ]; then
    link="$(readlink "$bin")"
    case "$link" in
      /*) real_bin="$link" ;;
      *) real_bin="$(cd "$(dirname "$bin")" && pwd)/$link" ;;
    esac
  fi
  echo "build-tools: codesign -vv $real_bin" >&2
  codesign -vv "$real_bin" >&2 || true
  echo "build-tools: otool -L $real_bin" >&2
  otool -L "$real_bin" >&2 || true
  lib="$(dirname "$real_bin")/libs/libQt6Core.6.dylib"
  if [ -e "$lib" ]; then
    echo "build-tools: otool -L $lib" >&2
    otool -L "$lib" >&2 || true
  fi
}

echo "build-tools: mkvalidator x86_64 (macOS 10.14) and arm64 (macOS 11.0)"
build_slice "$MKVALIDATOR_SRC" x86_64 10.14 "$WORK/mkvalidator-x86_64" mkvalidator
build_slice "$MKVALIDATOR_SRC" arm64 11.0 "$WORK/mkvalidator-arm64" mkvalidator
lipo -create \
  "$(find_tool "$WORK/mkvalidator-x86_64" mkvalidator)" \
  "$(find_tool "$WORK/mkvalidator-arm64" mkvalidator)" \
  -output "$OUT_DIR/mkvalidator"
chmod +x "$OUT_DIR/mkvalidator"

# mkclean 0.9.0 vendors no minilzo. CueFlux builds this tree with LZO off.
echo "build-tools: mkclean 0.9.0 x86_64 (macOS 10.14) and arm64 (macOS 11.0)"
build_slice "$MKCLEAN_SRC" x86_64 10.14 "$WORK/mkclean-x86_64" mkclean -DCONFIG_LZO1X=OFF
build_slice "$MKCLEAN_SRC" arm64 11.0 "$WORK/mkclean-arm64" mkclean -DCONFIG_LZO1X=OFF
lipo -create \
  "$(find_tool "$WORK/mkclean-x86_64" mkclean)" \
  "$(find_tool "$WORK/mkclean-arm64" mkclean)" \
  -output "$OUT_DIR/mkclean"
chmod +x "$OUT_DIR/mkclean"

# 10.14 x86_64 mkvmerge is deferred to Phase 4 (#170/#171).
# This bundle ships the official macOS arm64 binary only.
# Keep Contents/MacOS (libs, platforms, styles, and the rest) inside the
# .app. OUT_DIR/mkvmerge is a relative symlink so lipo and --version still
# use that path, and dyld's @executable_path stays inside the bundle.
echo "build-tools: downloading official arm64 mkvmerge 104.0"
DMG="$WORK/MKVToolNix-104.0-1-arm64.dmg"
curl -fL --retry 3 --retry-delay 2 -o "$DMG" "$DMG_URL"
echo "$DMG_SHA  $DMG" | shasum -a 256 -c -
MNT="$WORK/mnt"
mkdir -p "$MNT"
hdiutil attach -nobrowse -readonly -mountpoint "$MNT" "$DMG"
MKVMERGE_SRC="$(find "$MNT" -type f -path '*.app/Contents/MacOS/mkvmerge' | head -1)"
if [ -z "$MKVMERGE_SRC" ]; then
  echo "build-tools: mkvmerge not found in the DMG" >&2
  exit 1
fi
APP_SRC="$(cd "$(dirname "$MKVMERGE_SRC")/../.." && pwd)"
case "$APP_SRC" in
  *.app) ;;
  *)
    echo "build-tools: mkvmerge is not inside an .app ($APP_SRC)" >&2
    exit 1
    ;;
esac
APP_NAME="$(basename "$APP_SRC")"
MACOS_REL="$APP_NAME/Contents/MacOS"
echo "build-tools: staging $APP_NAME"
rm -rf "$OUT_DIR/$APP_NAME"
cp -R "$APP_SRC" "$OUT_DIR/$APP_NAME"
# Drop the download quarantine bit. It is not part of the code signature.
xattr -dr com.apple.quarantine "$OUT_DIR/$APP_NAME" || true
rm -f "$OUT_DIR/mkvmerge"
ln -s "$MACOS_REL/mkvmerge" "$OUT_DIR/mkvmerge"
# Same-directory aliases so a launcher that does not resolve the symlink
# still sees libs and Qt plugins next to argv[0].
for support in libs platforms styles imageformats iconengines audio multimedia tls locale data qt.conf; do
  if [ -e "$OUT_DIR/$MACOS_REL/$support" ]; then
    rm -rf "$OUT_DIR/$support"
    ln -s "$MACOS_REL/$support" "$OUT_DIR/$support"
  fi
done
echo "build-tools: otool -L mkvmerge"
otool -L "$OUT_DIR/mkvmerge"

cp "$ROOT/ThirdPartyNotices.txt" "$OUT_DIR/ThirdPartyNotices.txt"

echo "build-tools: verifying outputs in $OUT_DIR"
require_archs "$OUT_DIR/mkvalidator" x86_64 arm64
require_archs "$OUT_DIR/mkclean" x86_64 arm64
require_archs "$OUT_DIR/mkvmerge" arm64
require_minos_10_14 "$OUT_DIR/mkvalidator"
require_minos_10_14 "$OUT_DIR/mkclean"
require_mentions "$OUT_DIR/mkvalidator" mkvalidator
require_mentions "$OUT_DIR/mkclean" mkclean
mkvmerge_status=0
mkvmerge_out=""
set +e
mkvmerge_out="$("$OUT_DIR/mkvmerge" --version 2>&1)"
mkvmerge_status=$?
set -e
printf '%s\n' "$mkvmerge_out"
if [ "$mkvmerge_status" -ne 0 ] || ! printf '%s\n' "$mkvmerge_out" | grep -q mkvmerge; then
  diagnose_mkvmerge "$OUT_DIR/mkvmerge" "$mkvmerge_status" "$mkvmerge_out"
  exit 1
fi

echo "build-tools: OK ($OUT_DIR)"
