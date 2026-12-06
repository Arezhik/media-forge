# CueFlux

A native macOS app (SwiftUI, macOS 15.0 or later, universal for Apple silicon and Intel). CueFlux scans a folder for Matroska files and flags ones whose Cues are at the end, missing, or damaged, so they are harder to stream.

Phase 1 lists and flags. It does not optimize, and the window does not accept drops.

## Use the window

1. Choose a folder (File → Choose Folder…, or the toolbar). CueFlux remembers recent folders.
2. Press Scan. Stop leaves the files already checked.
3. The table shows Name, Folder, Size, and Cues. Filter to Needs Optimization to see the flagged files.
4. Settings → General → Scanning has Scan child folders. It starts on. Hidden folders, packages, and folders named Originals are skipped either way.

Help → Export Debug Log… writes a redacted log.

## Open it in Xcode and press Run

Open `Apps/CueFlux/App/CueFlux.xcodeproj`. The package `CueFluxKit` (module `CueFluxCore`) holds the scanner and the Cues check. Version 1.0.0 (build 1). Workflow: `.github/workflows/cueflux.yml`. Tags: `cueflux-vX.Y.Z`.

## Download the app that GitHub built

1. On GitHub, open **Actions** and choose the latest green **CueFlux CI** run (`.github/workflows/cueflux.yml`).
2. Download `CueFlux-universal.zip`.
3. The app isn't signed or notarized. Right-click it and choose **Open**, or go to **System Settings → Privacy & Security** and click **Open Anyway**. If macOS says the app is damaged, run `xattr -dr com.apple.quarantine /path/to/CueFlux.app`.

## Versioning

The version is MAJOR.MINOR.PATCH, plus a build number that goes up by 1 on every merged PR. Bump it in the same PR as the change with `scripts/bump-version.sh cueflux patch|minor|major` from the repo root. From `Apps/CueFlux`, `scripts/bump-version.sh patch|minor|major` forwards to that command. Docs-only and CI-only PRs don't bump. Each version gets an entry in CHANGELOG.md. Releases are tagged `cueflux-vX.Y.Z`.

## For developers

```bash
swift test      # the core package, on macOS or Linux
swift build
```

Both need `-Xswiftc -strict-concurrency=complete -Xswiftc -warnings-as-errors`.

- `scripts/bump-version.sh cueflux --check` from the repo root confirms the version agrees everywhere (CI runs the wrapper in `Apps/CueFlux/scripts/`, which calls the same script). `./scripts/verify-linux.sh cueflux` from the repo root runs this app's Linux checks.
