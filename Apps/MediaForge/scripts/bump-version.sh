#!/usr/bin/env bash
# Wrapper. The implementation is the repo-root scripts/bump-version.sh.
# From Apps/MediaForge: scripts/bump-version.sh <args...>
# is scripts/bump-version.sh mediaforge <args...> at the repo root.
set -eu
REPO="$(cd "$(dirname "$0")/../../.." && pwd)"
exec "$REPO/scripts/bump-version.sh" mediaforge "$@"
