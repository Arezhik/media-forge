# Changelog

All notable changes to CueFlux. Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Versions: [Semantic Versioning](https://semver.org/), MAJOR.MINOR.PATCH.

Every merged PR that changes the shipped app bumps the version in the same PR with `scripts/bump-version.sh cueflux patch|minor|major`, which also adds 1 to the build number and adds a stub section here. Fill it in with one line per user-visible change, under Added, Changed, Fixed, or Removed, with the PR or issue number. Docs-only and CI-only PRs don't bump.

## [Unreleased]

## [1.6.4] - 2026-12-28 (build 15)
### Fixed
- Changed: CueFlux UI can run embedded in MediaForge's MKV Tools (#212)

## [1.6.3] - 2026-12-28 (build 14)
### Fixed
- Extract CueFlux UI into the macOS-only CueFluxUI library product; standalone app behavior is unchanged. (#212)

## [1.6.2] - 2026-12-21 (build 13)
### Fixed
- Optimize finishes files whose names contain non-ASCII characters, instead of stopping with mkclean exit 254 (#162)
- A cached rescan no longer beach-balls the window: check totals stay instant, and scan rows refresh in groups instead of once per file

## [1.6.1] - 2026-12-13 (build 12)
### Fixed
- Fix: the "quit unexpectedly last time" prompt no longer reappears on every launch after a normal quit, and a hang alert is no longer raised when only the watchdog timer was delayed (#163)

## [1.6.0] - 2026-12-12 (build 11)
### Added
- CueFlux remembers the Cues of files it has already read, so a rescan skips unchanged files, and File > Export CSV… saves the files that need attention (End, Missing, Corrupt, Unreadable) as a CSV (#96)

## [1.5.1] - 2026-12-12 (build 10)
### Fixed
- The results list reuses its sorted and filtered rows instead of recomputing them for every cell (#132)

## [1.5.0] - 2026-12-11 (build 9)
### Added
- Diagnostics core: real-home redaction, run breadcrumbs, exception and fatal-signal breadcrumbs, hang watchdog, clean-exit marker (#131 #133)

## [1.4.0] - 2026-12-11 (build 8)
### Added
- Footer percent label while optimizing (#139)

## [1.3.0] - 2026-12-11 (build 7)
### Added
- Another folder originals option: choose a folder in Settings, same-name scanned folders keep separate subfolders, and the Optimize sheet and banner show where originals go (#138)

## [1.2.3] - 2026-12-11 (build 6)
### Fixed
- Core logic for the Another folder originals option: destination layout, safety checks, same-volume and cross-volume moves with rollback, and a runner hook; no screens yet (#137)

## [1.2.2] - 2026-12-11 (build 5)
### Fixed
- mkclean that goes silent for 10 minutes is stopped with a Timed out row, stopping it also stops its child processes, and the next file still runs (#144)

## [1.2.1] - 2026-12-11 (build 4)
### Fixed
- Optimize runs hold off App Nap, quitting removes the in-progress temporary file, the footer numbers each run from file 1 again, and progress redraws are grouped (#143)

## [1.2.0] - 2026-12-10 (build 3)
### Added
- The optimize footer starts again at file 1 when a new run begins on the same file, progress redraws are grouped, and quit removes the in-progress temporary file. (#132)

## [1.1.0] - 2026-12-05 (build 2)
### Added
- Optimize Selected… moves flagged files' Cues to the front with a bundled mkclean, keeping originals in an Originals folder or the Trash (#95)

## [1.0.0] - 2026-12-05 (build 1)

### Added

- Scans a folder for MKV files and flags ones whose Cues are at the end, missing, or damaged. (#94)
