#!/usr/bin/env bash
# Wrapper. The implementation is the repo-root scripts/verify-linux.sh.
# From Apps/MP4ToMKV: scripts/verify-linux.sh
# is ./scripts/verify-linux.sh mp4tomkv at the repo root.
set -eu
REPO="$(cd "$(dirname "$0")/../../.." && pwd)"
exec "$REPO/scripts/verify-linux.sh" mp4tomkv "$@"
