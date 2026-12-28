#!/usr/bin/env bash
# Run one macOS xcodebuild test in a dedicated git worktree.
#
# The primary checkout and Xcode's normal DerivedData are not touched.
# This is for the local Apple Silicon Mac. It is not a GitHub Actions runner.
#
# Usage:
#   scripts/verify-macos-worktree.sh <App> <only-testing> [branch-or-sha]
#
# Example:
#   scripts/verify-macos-worktree.sh MKVForge MKVForgeUITests/MainWindowSmokeUITests main
#
# Environment:
#   MF_WORKTREE       default: ../media-forge-agent-worktree next to this repo
#   MF_DERIVED_DATA   default: /tmp/mf-agent-derived-data
set -uo pipefail

primary="$(cd "$(dirname "$0")/.." && pwd)"
worktree="${MF_WORKTREE:-"$(cd "$primary/.." && pwd)/media-forge-agent-worktree"}"
derived="${MF_DERIVED_DATA:-/tmp/mf-agent-derived-data}"

usage() {
  awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"
}

if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]; then
  usage
  exit 0
fi

if [ "$#" -lt 2 ] || [ "$#" -gt 3 ]; then
  usage >&2
  exit 2
fi

APP="$1"
ONLY="$2"
REF="${3:-HEAD}"

case "$APP" in
  MKVForge|MP4SubRip|PGS2SRT|CueFlux|Recast|MKVTemper|MediaForgeCatalog|MediaForge) ;;
  MP4ToMKV|CueFluxMojave)
    echo "verify-macos-worktree: $APP stays on GitHub-hosted macOS CI" >&2
    exit 1
    ;;
  *)
    echo "verify-macos-worktree: unknown app '$APP'" >&2
    exit 1
    ;;
esac

if [ "$(uname -s)" != "Darwin" ]; then
  echo "verify-macos-worktree: xcodebuild runs on the Mac, not $(uname -s)." >&2
  echo "verify-macos-worktree: push the branch and use GitHub-hosted macOS CI while this machine is offline." >&2
  exit 1
fi

for bin in git xcodebuild xcodegen; do
  if ! command -v "$bin" >/dev/null 2>&1; then
    echo "verify-macos-worktree: $bin is not on PATH" >&2
    exit 1
  fi
done

if ! xcodebuild -version >/dev/null 2>&1; then
  echo "verify-macos-worktree: xcodebuild failed. Select Xcode 27.1 with xcode-select." >&2
  exit 1
fi

echo "verify-macos-worktree: fetching origin"
git -C "$primary" fetch --prune origin

if [ ! -d "$worktree/.git" ] && [ ! -f "$worktree/.git" ]; then
  echo "verify-macos-worktree: adding worktree $worktree"
  git -C "$primary" worktree add --detach "$worktree" HEAD
fi

if [ -n "$(git -C "$worktree" status --porcelain)" ]; then
  echo "verify-macos-worktree: $worktree is dirty. Leaving it and the primary checkout untouched." >&2
  git -C "$worktree" status --porcelain >&2
  exit 1
fi

if [ "$REF" = "HEAD" ]; then
  target="$(git -C "$primary" rev-parse HEAD)"
elif git -C "$primary" rev-parse --verify --quiet "refs/remotes/origin/$REF" >/dev/null; then
  target="origin/$REF"
elif git -C "$primary" rev-parse --verify --quiet "${REF}^{commit}" >/dev/null; then
  target="$REF"
else
  echo "verify-macos-worktree: no branch or commit '$REF'" >&2
  exit 1
fi

echo "verify-macos-worktree: checking out $target in $worktree"
git -C "$worktree" checkout --detach "$target"

spec="$worktree/Apps/$APP/App/project.yml"
if [ ! -f "$spec" ]; then
  echo "verify-macos-worktree: missing $spec" >&2
  exit 1
fi

echo "verify-macos-worktree: xcodegen generate"
(
  cd "$(dirname "$spec")"
  xcodegen generate --spec "$spec"
)

project="$worktree/Apps/$APP/App/$APP.xcodeproj"
log="$(mktemp)"
trap 'rm -f "$log"' EXIT

echo "verify-macos-worktree: xcodebuild test -only-testing:$ONLY"
set +e
xcodebuild test \
  -project "$project" \
  -scheme "$APP" \
  -destination "platform=macOS" \
  -derivedDataPath "$derived" \
  -only-testing:"$ONLY" >"$log" 2>&1
code=$?
set -e

# Keep the signal: compile errors, assertion failures, and the final status.
grep -E 'error:|:[0-9]+:[0-9]+: error:|XCTAssert|failed \(|Fatal error:|\*\* TEST (SUCCEEDED|FAILED) \*\*' "$log" || true
if ! grep -q '\*\* TEST ' "$log"; then
  echo "verify-macos-worktree: no TEST SUCCEEDED/FAILED line. Last lines:" >&2
  tail -n 40 "$log" >&2
fi
if [ "$code" -eq 0 ]; then
  echo "verify-macos-worktree: ** TEST SUCCEEDED **"
else
  echo "verify-macos-worktree: ** TEST FAILED ** (exit $code)" >&2
fi
exit "$code"
