# macOS worktree verification

`scripts/verify-macos-worktree.sh` runs one targeted `xcodebuild test` on the local Apple Silicon MacBook Pro (Xcode 27.1). It uses a dedicated git worktree and a private DerivedData directory so the primary checkout and the Xcode GUI caches stay untouched.

This repository is public. Do not register the Mac as a self-hosted GitHub Actions runner. CI and `release.yml` stay on GitHub-hosted runners. Do not change sleep settings (`pmset` is out of scope). No SSH or Tailscale setup is required.

## One-time Mac setup

1. Install Xcode 27.1 and select it:

   ```bash
   sudo xcode-select -s /Applications/Xcode.app
   xcodebuild -version
   ```

2. Install XcodeGen, MKVToolNix, and ffmpeg:

   ```bash
   brew install xcodegen mkvtoolnix ffmpeg
   ```

3. Grant Accessibility to Xcode (and to the app under test if macOS asks). XCUITest cannot click menus without it. System Settings → Privacy & Security → Accessibility.

4. The default worktree is the sibling directory `../media-forge-agent-worktree`. Override it with `MF_WORKTREE`. DerivedData defaults to `/tmp/mf-agent-derived-data` (`MF_DERIVED_DATA`).

## Run one test

From the primary clone:

```bash
scripts/verify-macos-worktree.sh MKVForge MKVForgeUITests/MainWindowSmokeUITests main
```

Arguments are `<App> <only-testing> [branch-or-sha]`. `App` is the Xcode scheme: `MKVForge`, `MP4SubRip`, `PGS2SRT`, `CueFlux`, `Recast`, `MKVTemper`, or `MediaForgeCatalog`. The script fetches `origin`, refuses a dirty worktree, checks out the branch or SHA detached in the worktree, runs `xcodegen generate` in `Apps/<App>/App`, then:

```bash
xcodebuild test \
  -project "Apps/${APP}/App/${APP}.xcodeproj" \
  -scheme "${APP}" \
  -destination "platform=macOS" \
  -derivedDataPath "/tmp/mf-agent-derived-data" \
  -only-testing:"${TEST_TARGET}"
```

Output is filtered to compile errors, `XCTAssert` failures, and `** TEST SUCCEEDED **` / `** TEST FAILED **`.

## When this Mac is the wrong place

| Situation | What to do |
| --- | --- |
| Mac is offline or asleep | Push the branch and use the GitHub-hosted macOS job. Do not wait on this machine and do not disable sleep. |
| `Apps/CueFlux/Mojave` or Xcode 16.4 | Always use GitHub-hosted CI. This script rejects `CueFluxMojave`. |
| `Apps/MP4ToMKV` | Out of the active set. This script rejects it. |
| `Apps/PGS2SRT` Vision tests | CI splits them: `macos-latest` runs the Vision tests, `xcode-27` builds the app. Do not collapse that split onto this one Mac. |

The script exits immediately on Linux. A Linux agent must not create the worktree or call `xcodebuild`.
