# Recast

Recast pairs names from a source folder with files in a target folder and renames those files. The window UI is a later phase.

## Layout

- `Package.swift` — `RecastKit`, product `RecastCore`. Listing, byte-order sort, rename planning, and the two-phase applier. No AppKit, SwiftUI, or Vision, so Linux `swift test` covers it.
- `App/` — SwiftUI app `Recast.xcodeproj`. Depends on `RecastCore`, MediaCore, and MediaUI. The window is a placeholder.
- The warning color is `WarningOrange` in MediaUI. Do not add a second orange in this app.

## Rules

- Never hand-edit `App/Recast.xcodeproj/project.pbxproj`. Edit `App/project.yml` and regenerate with `./scripts/verify-linux.sh` from `Apps/Recast`, or `./scripts/verify-linux.sh recast` from the repo root.
- Don't rename the package to `Recast`. The Xcode project uses that name, and the IDE drops the products when they share a name and a folder.
- Debug does not set `ARCHS` (`ONLY_ACTIVE_ARCH=YES`). Release is arm64 and x86_64.
- The app is not sandboxed. Pairing skips names that start with ".", and skips subfolders, symlinks, and packages. The source folder is never modified.
- Version with `scripts/bump-version.sh recast` from the repo root. The first release is 1.0.0 (build 1). Tags are `recast-vX.Y.Z`. `CHANGELOG.md` is required.
- Release zip `Recast-<version>-universal.zip` via `release.yml`, tag `recast-vX.Y.Z`.
- The Linux gate is the "Recast Linux tests" job in `.github/workflows/recast.yml` (working directory `Apps/Recast`): `bash scripts/bump-version.sh --check`, then `swift test` and `swift build`, both with `-Xswiftc -strict-concurrency=complete -Xswiftc -warnings-as-errors`. From the repo root, `./scripts/verify-linux.sh recast` is the same app gate.
