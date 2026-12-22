# Changelog

All notable changes to MKVTemper. Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Versions: [Semantic Versioning](https://semver.org/), MAJOR.MINOR.PATCH.

Every merged PR that changes the app bumps the version with `scripts/bump-version.sh mkvtemper patch|minor|major`, which also adds 1 to the build number. Docs-only and CI-only PRs don't bump.

## [Unreleased]

## [1.1.0] - 2026-12-21 (build 2)
### Added
- Fix Mode serial repair pipeline using RepairAdvisor (bare mkclean with automatic escalation to mkvmerge -> mkclean), post-repair mkvalidator verification gate (0 ERR + Cues at front), Output Folder and Save next to original modes with no-overwrite protection, free-space precheck, SIGTERM->2s->SIGKILL cancel, manifest import with staleness check and re-validation, post-scan handoff (including warnings-only Fix Warnings flow), and unresolved item export (#168).

### Fixed
- Non-ASCII path handling for mkclean, mkvalidator, and mkvmerge in both Scan Mode and Fix Mode via ASCII temp aliasing with stale work-file cleanup (#168).

## [1.0.0] - 2026-12-20 (build 1)
### Added
- First version of MKVTemper. Scan Matroska files with mkvalidator and export a schema v1 report (#167).
