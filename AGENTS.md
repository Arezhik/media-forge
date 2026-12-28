# media-forge

Monorepo for Arezhik's macOS media apps and the shared MediaForge package.
Read this before the first change.
Tool-use limits: Execution & Turn Efficiency (below).

## Execution & Turn Efficiency

- No blind exploration: never run `ls`, `find`, `tree`, `list_dir`, or broad repo searches. Use the repo map and the pre-packed files that run-issue.sh puts at the start of the prompt (sections "Repo map", "Pre-packed files", "Anchors"). If no map was given, run ONE `rg --files <scope>` once, not several.
- Hard read cap: Read at most 3 files beyond the pre-packed ones before your first edit, batched in ONE turn. Only files named in the task or listed in Anchors. Do not trace every downstream dependency when the interfaces are clear from the pre-packed code. Never re-read a file you already have; a pre-packed file is already in your prompt.
- Batch all reads: never read one file per turn. Read extras together in one command, for example `nl -ba A.swift B.swift`, or several read_file calls in the same turn.
- Edit early, test first: by turn 3, start writing or updating the failing test in `<pkg>/Tests/`. Record Red with `./scripts/tdd-step.sh <package-path> <filter>`, then edit `<pkg>/Sources/`. Do not edit that package's Sources before the Red record. A recorded Green for the same package, with tests unchanged, unlocks a refactor of its Sources. During the inner loop (any package still Red) do not run `./scripts/verify-linux.sh all`. Docs (`docs/**`, `*.md`), CI (`.github/**`), and `scripts/bump-version.sh` are outside the gate.
- Stay in scope: edit only the app and target the task names (for CueFlux Mojave: `Apps/CueFlux/Mojave/**`). Main-app files named in a task are reference only and are listed as "Mentioned but out of scope".
- If the task says to commit, push, or open a PR, do it. Otherwise leave git alone (the orchestrator script handles closeout).

## Layout

- `Packages/MediaForge` — canonical Swift package. Products: `MediaCore` (UITestingEnvironment, RollingLogStore, DebugLog with one category set, ProgressThrottle, ExternalTool locator, ToolCommand runner), `MediaUI`, and `MediaTesting` (UITestFixtureBuilder).
- `Apps/MKVForge` — MKV Forge (macOS 15), with its own package, version, and tags `mkvforge-vX.Y.Z`. Workflow: `.github/workflows/mkvforge.yml`.
- `Apps/MP4SubRip` — MP4SubRip (macOS 15), with its own package, version, and tags `mp4subrip-vX.Y.Z`. Workflow: `.github/workflows/mp4subrip.yml`.
- `Apps/PGS2SRT` — PGS2SRT (macOS 15), with its own package, version, and tags `pgs2srt-vX.Y.Z`. Workflow: `.github/workflows/pgs2srt.yml`.
- `Apps/CueFlux` — CueFlux (macOS 15), with its own package, version, and tags `cueflux-vX.Y.Z`. Workflow: `.github/workflows/cueflux.yml`. Version 1.0.0 (build 1).
- `Apps/Recast` — Recast (macOS 15), with its own package, version, and tags `recast-vX.Y.Z`. Workflow: `.github/workflows/recast.yml`. Version 1.0.0 (build 1). Sandbox is off.
- `Apps/MKVTemper` — MKVTemper (macOS 15 app; MKVTemperCore stays macOS 10.14), with its own package, version, and tags `mkvtemper-vX.Y.Z`. Workflow: `.github/workflows/mkvtemper.yml`. Version 1.0.0 (build 1). Sandbox is off. The shipped app is arm64-only.
- `Apps/MediaForgeCatalog` — MediaForgeCatalog (macOS 15). Internal developer catalog for MediaUI and MediaTesting. Not shipped and not released. Version 0.1.0 (build 1). Workflow: `.github/workflows/mediaforgecatalog.yml`.
- `Apps/MediaForge` — MediaForge host (macOS 15). Phase 1 shell. The Swift package is `Apps/MediaForge/MediaForgeHostKit` (package name MediaForgeHostKit, product MediaForgeHostCore). The app and Xcode project stay in `Apps/MediaForge/App`. Version 0.1.0 (build 1). Workflow: `.github/workflows/mediaforge.yml`. Sandbox is off.
- `scripts/` — shared local checks. `scripts/bump-version.sh <app>` checks or bumps one app (`mkvforge`, `mp4subrip`, `pgs2srt`, `cueflux`, `mediaforgecatalog`, `recast`, or `mkvtemper`) and tags `<app>-vX.Y.Z`. The catalog is not released. `scripts/verify-linux.sh` runs MediaForge and the root umbrella, then the apps, when given `all` or no arguments. `package` is MediaForge and the umbrella only. An app name runs that app. `Apps/<App>/scripts/bump-version.sh` and `verify-linux.sh` forward to these. `Apps/MKVForge/scripts/check-project.sh` stays an app script.
- `.github/workflows/ci.yml` — Linux and macOS `swift test` / `swift build` for MediaForge and the umbrella.
- `.github/workflows/mkvforge.yml` — MKVForge Linux tests, macOS tests, and the universal app.
- `.github/workflows/mp4subrip.yml` — MP4SubRip Linux tests, macOS tests, and the universal app.
- `.github/workflows/pgs2srt.yml` — PGS2SRT Linux tests, macOS tests, and the universal app.
- `.github/workflows/cueflux.yml` — CueFlux Linux tests, macOS tests, and the universal app.
- `.github/workflows/recast.yml` — Recast Linux tests, macOS tests, and the universal app.
- `.github/workflows/mkvtemper.yml` — MKVTemper Linux core tests, macOS tool and app builds, and the arm64 app zip.
- `.github/workflows/mediaforgecatalog.yml` — MediaForgeCatalog Linux tests, macOS tests, and the universal app. Not a release.

`Package.swift` at the repo root is a thin umbrella. It depends on
`.package(path: "Packages/MediaForge")` so the root is a valid Swift package.
Sources live only in `Packages/MediaForge`. Do not duplicate them in the root manifest.

`swift test` at the repo root does not run tests from a path dependency. Test
the canonical package with the command below. CI also runs a thin root
`swift test` so the umbrella manifest stays valid. That run does not replace
the canonical tests. `Apps/MKVForge/Package.swift`, `Apps/MP4SubRip/Package.swift`,
`Apps/PGS2SRT/Package.swift`, `Apps/CueFlux/Package.swift`, `Apps/Recast/Package.swift`, `Apps/MKVTemper/Package.swift`, `Apps/MediaForgeCatalog/Package.swift`, and `Apps/MediaForge/MediaForgeHostKit/Package.swift` are separate packages and are not root dependencies,
so `.github/workflows/ci.yml` keeps testing MediaForge and the umbrella.

## Locked rules

- MediaForge floor is macOS 15.
- All apps and MediaForge target macOS 15+. Newer UI APIs are availability-gated or stay in the app.
- Swift 6 strict concurrency and warnings-as-errors. Pass `-Xswiftc -strict-concurrency=complete -Xswiftc -warnings-as-errors` on every `swift test` and `swift build`.
- Never hand-edit `project.pbxproj`. Edit `project.yml` and regenerate with XcodeGen.
- Shared features go into `Packages/MediaForge` first. App-specific engines stay in the apps: PGS OCR/review, MP4 caption engines, MKV scan/remux matching, CueFlux folder scan and Cues inspection, Recast folder pairing and rename, `ConversionQueue` / `BatchRunner`, and track pickers. The one warning orange lives in MediaUI (`WarningOrange`).
- Releases use per-app tags `<app>-vX.Y.Z` (for example `mkvforge-v0.8.5`) via `.github/workflows/release.yml` on push to `main`. Not a single monorepo `vX.Y.Z`. There is one shared Releases page. Each app keeps its own semver and build number: MKV Forge is 1.2.0 (build 17), MP4SubRip is 1.0.0 (build 16), PGS2SRT is 1.0.0 (build 12), CueFlux is 1.0.0 (build 1), Recast is 1.0.0 (build 1), tagged `recast-vX.Y.Z`, and MKVTemper is 1.0.0 (build 1), tagged `mkvtemper-vX.Y.Z`. MKVTemper's arm64 zip is produced by `.github/workflows/mkvtemper.yml`; `release.yml` stays on the universal apps.
- MediaForgeCatalog is an internal developer catalog. It is not shipped. Do not add it to `release.yml`.
- One PR per phase. Green CI is required. Arezhik tests on a Mac before merge.
- `MediaCore` and `MediaTesting` stay Linux-buildable: no AppKit, SwiftUI, or Vision imports. `MediaUI` may import SwiftUI only inside `#if canImport(SwiftUI)`, with a Linux-safe type outside that guard, so Linux `swift test` still passes.
- CI pins Swift 6.2.4 (`container: image: swift:6.2.4` on the Linux job), matching mkv-forge, pgs2srt, and mp4-sub-rip. Change that pin only together with this file.

## Tests

```bash
swift test --package-path Packages/MediaForge -Xswiftc -strict-concurrency=complete -Xswiftc -warnings-as-errors
swift build --package-path Packages/MediaForge -Xswiftc -strict-concurrency=complete -Xswiftc -warnings-as-errors
```

Inner-loop runs go through `./scripts/tdd-step.sh <package-path> <filter>`, not a broad `./scripts/verify-linux.sh all`. The guard keys `.grok/tdd-state.json` by package root. A passing filtered run with exit 0 records Green for that package only. A failing run records Red. Zero matched tests record neither. A compile error under `<pkg>/Tests/` is Red. A compile error under `<pkg>/Sources/` or in `Package.swift` does not advance state. `./scripts/tdd-step.sh` rejects `Apps/MP4ToMKV`. On Linux it prepends `/tmp/ncurses-lib` and `/workspace/macos-dev-test/tmp/lib` to `LD_LIBRARY_PATH` only when those directories exist, and it exits non-zero when `swift` is missing. Modern packages pass `-strict-concurrency=complete` and `-warnings-as-errors`. `Apps/CueFlux/Mojave` omits `-strict-concurrency=complete`.

```bash
./scripts/tdd-step.sh Packages/MediaForge MediaCoreTests
./scripts/tdd-step.sh Apps/MKVForge MKVForgeCoreTests
./scripts/tdd-step.sh Apps/MP4SubRip MP4SubRipCoreTests
./scripts/tdd-step.sh Apps/PGS2SRT PGSCoreTests
./scripts/tdd-step.sh Apps/CueFlux CueFluxCoreTests
./scripts/tdd-step.sh Apps/CueFlux/Mojave CueFluxMojaveCoreTests
./scripts/tdd-step.sh Apps/Recast RecastCoreTests
./scripts/tdd-step.sh Apps/MKVTemper MKVTemperCoreTests
./scripts/tdd-step.sh Apps/MediaForgeCatalog MediaForgeCatalogCoreTests
./scripts/tdd-step.sh Apps/MediaForge/MediaForgeHostKit HostModuleTests
```

`Apps/PGS2SRT` also filters as `PGSGenTests` or `ReviewDelegateProxyTests`. `Apps/CueFlux/Mojave` also filters as `CueFluxMojaveOriginalsTests`. Do not point `tdd-step.sh` at `Apps/MP4ToMKV`.

MKVTemper's app is macOS 15 and arm64-only. `MKVTemperCore` stays source-compatible with macOS 10.14 (`Apps/MKVTemper/scripts/check-10.14-apis.sh`). `tdd-step.sh` still passes strict concurrency for `Apps/MKVTemper` because that package builds as a modern Swift package. Do not add AppKit or a newer API to `MKVTemperCore`.

`scripts/bump-version.sh <app>` is the only version edit. Docs-only, CI-only, and test-only changes do not bump. A production source or accessibility-identifier change bumps with `./scripts/bump-version.sh <app> patch` and must pass `./scripts/bump-version.sh <app> --check`. The TDD gate does not block `scripts/bump-version.sh`.

`scripts/swift-outline.py <file>` prints `start_line-end_line | kind | declaration` for a Swift file or directory. Use it instead of reading a whole source file when you only need the shape.

When `swift` is on PATH, `./scripts/verify-linux.sh` (or `./scripts/verify-linux.sh all`) runs the MediaForge `swift test` and `swift build` commands above, then the root umbrella `swift test`, with the same strict flags, then each app (XcodeGen when a binary is available, that app's non-Swift checks, then `swift test` and `swift build` from the app directory). The MediaForge host runs `swift test` and `swift build` in `Apps/MediaForge/MediaForgeHostKit`; XcodeGen and the version check stay in `Apps/MediaForge`. `./scripts/verify-linux.sh package` stops after MediaForge and the umbrella. `./scripts/verify-linux.sh mkvforge` (or `mp4subrip`, `pgs2srt`, `cueflux`, `mediaforgecatalog`, `mediaforge`, `recast`, or `mkvtemper`) runs only that app. On a Linux machine with no Swift toolchain, the package portion prints that GitHub Actions will run those commands and does not fail; each app portion still runs its non-Swift checks, prints the app `swift` commands, and does not fail. Missing `xcodegen` is not a failure. The same Linux library-path shim as `tdd-step.sh` runs first, and it changes nothing when those directories are absent.

## Where you run

You work on Linux. Do not install or upgrade Swift here. Do not hand-edit `project.pbxproj`. Versions change with `scripts/bump-version.sh <app>` from the repo root (`mkvforge`, `mp4subrip`, `pgs2srt`, `cueflux`, `mediaforgecatalog`, `recast`, or `mkvtemper`). The copy in each `Apps/<App>/scripts/` forwards to that command. Every bump also adds 1 to the build number. Docs-only and CI-only PRs don't bump. MKV Forge is 1.2.0 (build 17), tagged `mkvforge-vX.Y.Z`. MP4SubRip is 1.0.0 (build 16), tagged `mp4subrip-vX.Y.Z`. PGS2SRT is 1.0.0 (build 12), tagged `pgs2srt-vX.Y.Z`. CueFlux is 1.0.0 (build 1), tagged `cueflux-vX.Y.Z`. Recast is 1.0.0 (build 1), tagged `recast-vX.Y.Z`. MKVTemper is 1.0.0 (build 1), tagged `mkvtemper-vX.Y.Z`. PGS2SRT has no `CHANGELOG.md`; `--check` still requires `project.pbxproj` and `App/project.yml` to agree, and the script does not create a changelog. `--check-against` allows an unchanged version and build. The build must rise when the version changes, and the build must not go down.
