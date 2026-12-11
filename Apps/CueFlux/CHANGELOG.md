# Changelog

All notable changes to CueFlux. Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Versions: [Semantic Versioning](https://semver.org/), MAJOR.MINOR.PATCH.

Every merged PR that changes the shipped app bumps the version in the same PR with `scripts/bump-version.sh cueflux patch|minor|major`, which also adds 1 to the build number and adds a stub section here. Fill it in with one line per user-visible change, under Added, Changed, Fixed, or Removed, with the PR or issue number. Docs-only and CI-only PRs don't bump.

## [Unreleased]

## [1.2.1] - 2026-12-11 (build 4)
### Fixed
- CueFlux stops mkclean after 10 minutes with no output and reports the file as Timed out, leaving the original unchanged (#132)

## [1.2.0] - 2026-12-10 (build 3)
### Added
- The optimize footer starts again at file 1 when a new run begins on the same file, progress redraws are grouped, and quit removes the in-progress temporary file. (#132)

## [1.1.0] - 2026-12-05 (build 2)
### Added
- Optimize Selected… moves flagged files' Cues to the front with a bundled mkclean, keeping originals in an Originals folder or the Trash (#95)

## [1.0.0] - 2026-12-05 (build 1)

### Added

- Scans a folder for MKV files and flags ones whose Cues are at the end, missing, or damaged. (#94)
