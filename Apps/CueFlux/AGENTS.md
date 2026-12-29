# CueFlux

Phase 1 scans a folder of Matroska files and flags Cues that are at the end, missing, or damaged. It does not optimize.

## Layout

- `Package.swift` — `CueFluxKit`, product `CueFluxCore`. Folder scan, EBML Cues inspection, and list wording. No AppKit, SwiftUI, or Vision, so Linux `swift test` covers it. `CueFluxUI` (macOS-only) holds the UI; the standalone app target keeps `@main` and the app delegate.
- `App/` — SwiftUI app `CueFlux.xcodeproj`. Depends on `CueFluxCore`, `CueFluxUI`, MediaCore, and MediaUI.
- `App/CueFluxUITests` — one empty-window smoke. CI builds it (`build-for-testing`) and does not run it.
- The warning color is `WarningOrange` in MediaUI. Do not add a second orange in this app.

## Rules

- Never hand-edit `App/CueFlux.xcodeproj/project.pbxproj`. Edit `App/project.yml` and regenerate with `./scripts/verify-linux.sh` from `Apps/CueFlux`, or `./scripts/verify-linux.sh cueflux` from the repo root.
- Don't rename the package to `CueFlux`. The Xcode project uses that name, and the IDE drops the products when they share a name and a folder.
- Debug does not set `ARCHS` (`ONLY_ACTIVE_ARCH=YES`). Release is arm64 and x86_64.
- Phase 1 has no checkbox column, no Optimize item, and no drops. Choose Folder… uses a folder panel and a security-scoped bookmark. The app is sandboxed.
- Version with `scripts/bump-version.sh cueflux` from the repo root. The first release is 1.0.0 (build 1). Tags are `cueflux-vX.Y.Z`. `CHANGELOG.md` is required.
- The Linux gate is the "CueFlux Linux tests" job in `.github/workflows/cueflux.yml` (working directory `Apps/CueFlux`): `bash scripts/bump-version.sh --check`, then `swift test` and `swift build`, both with `-Xswiftc -strict-concurrency=complete -Xswiftc -warnings-as-errors`. From the repo root, `./scripts/verify-linux.sh cueflux` is the same app gate.
