#!/usr/bin/env bash
# verify-linux.sh: Linux-host verification for the media-forge monorepo.
#
# Usage (from the repo root):
#   scripts/verify-linux.sh                 MediaForge, the root umbrella, then all apps
#   scripts/verify-linux.sh all             same as no arguments
#   scripts/verify-linux.sh package         MediaForge and the root umbrella only
#   scripts/verify-linux.sh <app>           one app: mkvforge, mp4subrip, pgs2srt, cueflux, mediaforgecatalog, mediaforge, recast, mkvtemper, or mp4tomkv
#
# Apps/<App>/scripts/verify-linux.sh is a wrapper that selects that app and
# forwards every argument here.
#
# Package mode runs the same strict swift test and swift build commands as
# .github/workflows/ci.yml. When swift is not on PATH, it prints those commands
# and exits 0.
#
# An app run regenerates that app's Xcode project with XcodeGen when a binary
# is available (missing xcodegen is not a failure), runs the app's non-Swift
# checks from the app directory, then swift test and swift build. The MediaForge
# host runs those swift commands in Apps/MediaForge/MediaForgeHostKit. XcodeGen
# and the version check stay in Apps/MediaForge. Non-Swift
# checks are Apps/MKVForge/scripts/check-project.sh for MKV Forge, and
# scripts/bump-version.sh <app> --check for every app, including mkvtemper.
# mkvtemper runs Apps/MKVTemper/scripts/check-10.14-apis.sh, regenerates
# Apps/MKVTemper/App with XcodeGen, runs scripts/bump-version.sh mkvtemper
# --check, then swift test and swift build for Apps/MKVTemper with the same
# strict-concurrency flags as the other apps. When swift is not on PATH, the
# app run prints the swift commands and continues (it does not fail).
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"

# Prepend host-only Swift runtime libs when those directories exist. CI images
# do not have them, so LD_LIBRARY_PATH stays untouched there.
prepend_linux_runtime_libs() {
  if [ "$(uname -s)" != "Linux" ]; then
    return 0
  fi
  local extra="" dir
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
}
prepend_linux_runtime_libs

show_help() {
  awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"
}

if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]; then
  show_help
  exit 0
fi

TARGET="${1:-all}"
if [ "$#" -gt 1 ]; then
  echo "verify-linux: unexpected extra arguments: ${*:2}" >&2
  exit 1
fi

case "$TARGET" in
  all|package|mkvforge|mp4subrip|pgs2srt|cueflux|mediaforgecatalog|mediaforge|recast|mkvtemper|mp4tomkv) ;;
  *)
    echo "verify-linux: unknown target '$TARGET' (use all, package, mkvforge, mp4subrip, pgs2srt, cueflux, mediaforgecatalog, mediaforge, recast, mkvtemper, or mp4tomkv)" >&2
    exit 1
    ;;
esac

app_root_for() {
  case "$1" in
    mkvforge) printf '%s\n' "$REPO/Apps/MKVForge" ;;
    mp4subrip) printf '%s\n' "$REPO/Apps/MP4SubRip" ;;
    pgs2srt) printf '%s\n' "$REPO/Apps/PGS2SRT" ;;
    cueflux) printf '%s\n' "$REPO/Apps/CueFlux" ;;
    mediaforgecatalog) printf '%s\n' "$REPO/Apps/MediaForgeCatalog" ;;
    mediaforge) printf '%s\n' "$REPO/Apps/MediaForge" ;;
    recast) printf '%s\n' "$REPO/Apps/Recast" ;;
    mkvtemper) printf '%s\n' "$REPO/Apps/MKVTemper" ;;
    mp4tomkv) printf '%s\n' "$REPO/Apps/MP4ToMKV" ;;
    *)
      echo "verify-linux: unknown app $1" >&2
      exit 1
      ;;
  esac
}

run_package() {
  (
    cd "$REPO"
    if ! command -v swift >/dev/null 2>&1; then
      cat <<'EOF'
swift is not on PATH.
GitHub Actions Linux (swift:6.2.4) and macOS jobs will run:
  swift test --package-path Packages/MediaForge -Xswiftc -strict-concurrency=complete -Xswiftc -warnings-as-errors
  swift build --package-path Packages/MediaForge -Xswiftc -strict-concurrency=complete -Xswiftc -warnings-as-errors
  swift test -Xswiftc -strict-concurrency=complete -Xswiftc -warnings-as-errors
EOF
      exit 0
    fi

    echo "verify-linux: MediaForge package tests"
    swift test --package-path Packages/MediaForge -Xswiftc -strict-concurrency=complete -Xswiftc -warnings-as-errors
    echo "verify-linux: MediaForge package build"
    swift build --package-path Packages/MediaForge -Xswiftc -strict-concurrency=complete -Xswiftc -warnings-as-errors
    echo "verify-linux: root umbrella tests"
    swift test -Xswiftc -strict-concurrency=complete -Xswiftc -warnings-as-errors
  )
}

verify_cueflux_mojave() {
  echo "verify-linux: running Mojave API check"
  bash "$REPO/Apps/CueFlux/Mojave/scripts/check-mojave-apis.sh"
  if command -v swift >/dev/null 2>&1; then
    echo "verify-linux: running swift build --package-path Apps/CueFlux/Mojave"
    (
      cd "$REPO"
      swift build --package-path Apps/CueFlux/Mojave
      swift test --package-path Apps/CueFlux/Mojave
    )
  else
    cat <<'EOF'
verify-linux: swift is not on PATH.
GitHub Actions will run:
  swift build --package-path Apps/CueFlux/Mojave
  swift test --package-path Apps/CueFlux/Mojave
EOF
  fi
}

verify_mkvtemper() {
  echo "verify-linux: running MKVTemper 10.14 API check"
  bash "$REPO/Apps/MKVTemper/scripts/check-10.14-apis.sh"

  local app_root spec bin
  app_root="$(app_root_for mkvtemper)"
  spec="$app_root/App/project.yml"
  if [ -f "$spec" ]; then
    local default_xcodegen="/workspace/macos-dev-test/projects/mkv-forge/icon/tools/XcodeGen-2.48.0/.build/x86_64-unknown-linux-gnu/release/xcodegen"
    bin=""
    if [ -n "${XCODEGEN:-}" ] && [ -x "${XCODEGEN}" ]; then
      bin="$XCODEGEN"
    elif command -v xcodegen >/dev/null 2>&1; then
      bin="$(command -v xcodegen)"
    elif [ -x "$default_xcodegen" ]; then
      bin="$default_xcodegen"
    fi
    if [ -n "$bin" ]; then
      echo "verify-linux: generating Xcode project from $spec"
      (
        cd "$(dirname "$spec")"
        "$bin" generate --spec "$spec"
      )
    else
      echo "verify-linux: xcodegen not found; skipping XcodeGen." >&2
      echo "verify-linux: set XCODEGEN to an executable binary, or install xcodegen on PATH." >&2
      echo "verify-linux: GitHub Actions Linux containers do not have xcodegen; continuing." >&2
    fi
  else
    echo "verify-linux: no project.yml found; skipping XcodeGen"
  fi

  echo "verify-linux: running scripts/bump-version.sh mkvtemper --check"
  "$REPO/scripts/bump-version.sh" mkvtemper --check

  if command -v swift >/dev/null 2>&1; then
    echo "verify-linux: running swift test --package-path Apps/MKVTemper"
    (
      cd "$REPO"
      swift test --package-path Apps/MKVTemper -Xswiftc -strict-concurrency=complete -Xswiftc -warnings-as-errors
      echo "verify-linux: running swift build --package-path Apps/MKVTemper"
      swift build --package-path Apps/MKVTemper -Xswiftc -strict-concurrency=complete -Xswiftc -warnings-as-errors
    )
  else
    cat <<'EOF'
verify-linux: swift is not on PATH.
GitHub Actions will run:
  swift test --package-path Apps/MKVTemper -Xswiftc -strict-concurrency=complete -Xswiftc -warnings-as-errors
  swift build --package-path Apps/MKVTemper -Xswiftc -strict-concurrency=complete -Xswiftc -warnings-as-errors
EOF
  fi
}

verify_mp4tomkv() {
  echo "verify-linux: running MP4ToMKV Mojave API check"
  bash "$REPO/Apps/MP4ToMKV/scripts/check-mojave-apis.sh"

  local app_root spec bin
  app_root="$(app_root_for mp4tomkv)"
  spec="$app_root/App/project.yml"
  if [ -f "$spec" ]; then
    local default_xcodegen="/workspace/macos-dev-test/projects/mkv-forge/icon/tools/XcodeGen-2.48.0/.build/x86_64-unknown-linux-gnu/release/xcodegen"
    bin=""
    if [ -n "${XCODEGEN:-}" ] && [ -x "${XCODEGEN}" ]; then
      bin="$XCODEGEN"
    elif command -v xcodegen >/dev/null 2>&1; then
      bin="$(command -v xcodegen)"
    elif [ -x "$default_xcodegen" ]; then
      bin="$default_xcodegen"
    fi
    if [ -n "$bin" ]; then
      echo "verify-linux: generating Xcode project from $spec"
      (
        cd "$(dirname "$spec")"
        "$bin" generate --spec "$spec"
      )
    else
      echo "verify-linux: xcodegen not found; skipping XcodeGen." >&2
      echo "verify-linux: set XCODEGEN to an executable binary, or install xcodegen on PATH." >&2
      echo "verify-linux: GitHub Actions Linux containers do not have xcodegen; continuing." >&2
    fi
  else
    echo "verify-linux: no project.yml found; skipping XcodeGen"
  fi

  echo "verify-linux: running scripts/bump-version.sh mp4tomkv --check"
  "$REPO/scripts/bump-version.sh" mp4tomkv --check

  if command -v swift >/dev/null 2>&1; then
    echo "verify-linux: running swift test --package-path Apps/MP4ToMKV"
    (
      cd "$REPO"
      # Swift 5 package for macOS 10.14. Do not pass strict-concurrency flags.
      swift test --package-path Apps/MP4ToMKV
      echo "verify-linux: running swift build --package-path Apps/MP4ToMKV"
      swift build --package-path Apps/MP4ToMKV
    )
  else
    cat <<'EOF'
verify-linux: swift is not on PATH.
GitHub Actions will run:
  swift test --package-path Apps/MP4ToMKV
  swift build --package-path Apps/MP4ToMKV
EOF
  fi
}

verify_app() {
  local app="$1"
  local app_root
  app_root="$(app_root_for "$app")"
  [ -d "$app_root" ] || { echo "verify-linux: missing app directory $app_root" >&2; exit 1; }

  (
    ROOT="$app_root"
    cd "$ROOT"
    echo "verify-linux: $app ($ROOT)"

    DEFAULT_XCODEGEN="/workspace/macos-dev-test/projects/mkv-forge/icon/tools/XcodeGen-2.48.0/.build/x86_64-unknown-linux-gnu/release/xcodegen"

    # Honor XCODEGEN when it is set and executable. Otherwise use xcodegen on PATH,
    # then the default Linux binary. Missing xcodegen is not a failure: GitHub
    # Actions Linux containers do not have this binary.
    XCODEGEN_BIN=""
    if [ -n "${XCODEGEN:-}" ] && [ -x "${XCODEGEN}" ]; then
      XCODEGEN_BIN="$XCODEGEN"
    elif command -v xcodegen >/dev/null 2>&1; then
      XCODEGEN_BIN="$(command -v xcodegen)"
    elif [ -x "$DEFAULT_XCODEGEN" ]; then
      XCODEGEN_BIN="$DEFAULT_XCODEGEN"
    fi

    SPEC=""
    if [ -f "$ROOT/App/project.yml" ]; then
      SPEC="$ROOT/App/project.yml"
    elif [ -f "$ROOT/project.yml" ]; then
      SPEC="$ROOT/project.yml"
    fi

    if [ -n "$SPEC" ]; then
      if [ -n "$XCODEGEN_BIN" ]; then
        echo "verify-linux: generating Xcode project from $SPEC"
        SPEC_DIR="$(cd "$(dirname "$SPEC")" && pwd)"
        (
          cd "$SPEC_DIR"
          "$XCODEGEN_BIN" generate --spec "$SPEC"
        )
      else
        echo "verify-linux: xcodegen not found; skipping XcodeGen." >&2
        echo "verify-linux: set XCODEGEN to an executable binary, or install xcodegen on PATH." >&2
        echo "verify-linux: GitHub Actions Linux containers do not have xcodegen; continuing." >&2
      fi
    else
      echo "verify-linux: no project.yml found; skipping XcodeGen"
    fi

    # CueFlux Mojave is a second XcodeGen spec. Same skip-if-missing behavior.
    if [ "$app" = "cueflux" ] && [ -f "$ROOT/Mojave/App/project.yml" ]; then
      MOJAVE_SPEC="$ROOT/Mojave/App/project.yml"
      if [ -n "$XCODEGEN_BIN" ]; then
        echo "verify-linux: generating Xcode project from $MOJAVE_SPEC"
        SPEC_DIR="$(cd "$(dirname "$MOJAVE_SPEC")" && pwd)"
        (
          cd "$SPEC_DIR"
          "$XCODEGEN_BIN" generate --spec "$MOJAVE_SPEC"
        )
      else
        echo "verify-linux: xcodegen not found; skipping Mojave XcodeGen." >&2
        echo "verify-linux: set XCODEGEN to an executable binary, or install xcodegen on PATH." >&2
        echo "verify-linux: GitHub Actions Linux containers do not have xcodegen; continuing." >&2
      fi
    fi

    # Run check-project.sh from the app directory when that app has one.
    # Never run bump-version.sh without --check (that would bump the version).
    if [ -x "$ROOT/scripts/check-project.sh" ]; then
      echo "verify-linux: running scripts/check-project.sh"
      "$ROOT/scripts/check-project.sh"
    fi
    echo "verify-linux: running scripts/bump-version.sh $app --check"
    "$REPO/scripts/bump-version.sh" "$app" --check

    # The MediaForge host app stays in Apps/MediaForge. Its Swift package
    # lives in MediaForgeHostKit so Xcode does not identify it by the app
    # folder name (that name collides with Packages/MediaForge).
    SWIFT_ROOT="$ROOT"
    if [ "$app" = "mediaforge" ]; then
      SWIFT_ROOT="$ROOT/MediaForgeHostKit"
    fi

    if command -v swift >/dev/null 2>&1; then
      echo "verify-linux: running swift test --package-path ${SWIFT_ROOT#"$REPO"/}"
      (
        cd "$SWIFT_ROOT"
        swift test -Xswiftc -strict-concurrency=complete -Xswiftc -warnings-as-errors
        echo "verify-linux: running swift build"
        swift build -Xswiftc -strict-concurrency=complete -Xswiftc -warnings-as-errors
      )
    else
      cat <<EOF
verify-linux: swift is not on PATH.
GitHub Actions will run these commands from ${SWIFT_ROOT#"$REPO"/}:
  swift test -Xswiftc -strict-concurrency=complete -Xswiftc -warnings-as-errors
  swift build -Xswiftc -strict-concurrency=complete -Xswiftc -warnings-as-errors
EOF
    fi

    echo "verify-linux: all checks passed"
  )
}

case "$TARGET" in
  package)
    run_package
    ;;
  all)
    run_package
    verify_app mkvforge
    verify_app mp4subrip
    verify_app pgs2srt
    verify_app cueflux
    verify_cueflux_mojave
    verify_app mediaforgecatalog
    verify_app mediaforge
    verify_app recast
    verify_mkvtemper
    verify_mp4tomkv
    echo "verify-linux: all targets passed"
    ;;
  cueflux)
    verify_app cueflux
    verify_cueflux_mojave
    ;;
  mkvtemper)
    verify_mkvtemper
    ;;
  mp4tomkv)
    verify_mp4tomkv
    ;;
  mkvforge|mp4subrip|pgs2srt|mediaforgecatalog|mediaforge|recast)
    verify_app "$TARGET"
    ;;
esac

# Optional TDD retrospective (only on full verification closeouts)
if { [ "$TARGET" = "all" ] || [ "$TARGET" = "package" ]; } && [ -x "$REPO/scripts/run-tdd-retro.sh" ]; then
  "$REPO/scripts/run-tdd-retro.sh" || true
fi
