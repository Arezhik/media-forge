#!/usr/bin/env bash
# Wrapper. The implementation is the repo-root scripts/bump-version.sh.
# From Apps/MP4ToMKV: scripts/bump-version.sh <args...>
# is scripts/bump-version.sh mp4tomkv <args...> at the repo root.
set -eu
REPO="$(cd "$(dirname "$0")/../../.." && pwd)"
exec "$REPO/scripts/bump-version.sh" mp4tomkv "$@"
