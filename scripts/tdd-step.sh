#!/usr/bin/env bash
# Run one package filter and record Red or Green for that package only.
#
# Usage (from anywhere):
#   scripts/tdd-step.sh <package-path> <test-filter>
#
# Examples:
#   ./scripts/tdd-step.sh Packages/MediaForge MediaCoreTests
#   ./scripts/tdd-step.sh Apps/CueFlux/Mojave CueFluxMojaveCoreTests
#
# Apps/MP4ToMKV is rejected. Modern packages pass
# -strict-concurrency=complete and -warnings-as-errors. CueFlux Mojave omits
# -strict-concurrency=complete. On Linux, existing ncurses/lib dirs are
# prepended to LD_LIBRARY_PATH when they are present so CI is unchanged.
set -uo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"

if [ "$#" -ne 2 ]; then
  echo "usage: scripts/tdd-step.sh <package-path> <test-filter>" >&2
  exit 2
fi

pkg_input="$1"
filter="$2"

if [ -z "$filter" ]; then
  echo "tdd-step: test filter is required" >&2
  exit 2
fi

case "$pkg_input" in
  /*) pkg_abs="$pkg_input" ;;
  *) pkg_abs="$root/$pkg_input" ;;
esac

if [ ! -d "$pkg_abs" ]; then
  echo "tdd-step: package path not found: $pkg_input" >&2
  exit 1
fi

pkg_abs="$(cd "$pkg_abs" && pwd)"
case "$pkg_abs" in
  "$root"/*) rel="${pkg_abs#"$root"/}" ;;
  *)
    echo "tdd-step: package must be inside the repo: $pkg_input" >&2
    exit 1
    ;;
esac
rel="${rel%/}"

case "$rel" in
  Apps/MP4ToMKV|Apps/MP4ToMKV/*)
    echo "tdd-step: Apps/MP4ToMKV is excluded" >&2
    exit 1
    ;;
esac

if [ ! -f "$root/$rel/Package.swift" ]; then
  echo "tdd-step: no Package.swift at $rel" >&2
  exit 1
fi

if [ "$(uname -s)" = "Linux" ]; then
  extra=""
  for dir in /tmp/ncurses-lib /workspace/macos-dev-test/tmp/lib; do
    if [ -d "$dir" ]; then
      extra="${extra:+$extra:}$dir"
    fi
  done
  if [ -n "$extra" ]; then
    if [ -n "${LD_LIBRARY_PATH:-}" ]; then
      export LD_LIBRARY_PATH="${extra}:${LD_LIBRARY_PATH}"
    else
      export LD_LIBRARY_PATH="${extra}"
    fi
  fi
fi

if ! command -v swift >/dev/null 2>&1; then
  echo "tdd-step: swift is not on PATH" >&2
  exit 1
fi

flags=(-Xswiftc -warnings-as-errors)
if [ "$rel" != "Apps/CueFlux/Mojave" ]; then
  flags=(-Xswiftc -strict-concurrency=complete "${flags[@]}")
fi

log="$(mktemp)"
trap 'rm -f "$log"' EXIT

set +e
(
  cd "$root"
  swift test --package-path "$rel" --filter "$filter" "${flags[@]}"
) >"$log" 2>&1
code=$?
set -e

cat "$log"
python3 "$root/scripts/tdd_guard.py" record --log "$log" --exit "$code" --package "$rel"
exit "$code"
