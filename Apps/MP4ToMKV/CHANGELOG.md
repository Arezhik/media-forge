# Changelog

All notable changes to MP4 to MKV. Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Versions: [Semantic Versioning](https://semver.org/), MAJOR.MINOR.PATCH.

Every merged PR that changes the app bumps the version with `scripts/bump-version.sh mp4tomkv patch|minor|major`, which also adds 1 to the build number. Docs-only and CI-only PRs don't bump.

## [Unreleased]

## [1.1.0] - 2026-12-24 (build 2)
### Added
- Extract discrete EIA-608 (`c608`) subtitle tracks to SRT during conversion and include matching sibling SRT sidecars in the output MKV; allow stopping an active conversion batch (#190).

## [1.0.0] - 2026-12-22 (build 1)
### Added
- Convert `.mp4` and `.m4v` files in a folder, including child folders, to `.mkv` with the installed mkvmerge. Originals move into a backup folder and keep their subfolder path. An existing `.mkv` is left in place (#179).
