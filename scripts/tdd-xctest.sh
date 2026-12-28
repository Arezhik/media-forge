#!/usr/bin/env bash
# Run the strict MediaForge suite and record red/green for the Grok hook.
# A filtered run can record red. Only a full run can record green.
set -uo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
log="$(mktemp)"
trap 'rm -f "$log"' EXIT

full=1
for arg in "$@"; do
  case "$arg" in
    --filter|--filter=*|--skip|--skip=*) full=0 ;;
  esac
done

set +e
swift test --package-path Packages/MediaForge \
  -Xswiftc -strict-concurrency=complete \
  -Xswiftc -warnings-as-errors "$@" 2>&1 | tee "$log"
code="${PIPESTATUS[0]}"
set -e
python3 "$root/scripts/tdd_guard.py" record --log "$log" --exit "$code" --package Packages/MediaForge --full-suite "$full"

# Optional TDD retrospective (only on full-suite closeouts)
if [ "$full" -eq 1 ] && [ -x "$root/scripts/run-tdd-retro.sh" ]; then
  "$root/scripts/run-tdd-retro.sh" || true
fi

exit "$code"
