# Changelog

All notable changes to MediaForgeCatalog. Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Versions: [Semantic Versioning](https://semver.org/), MAJOR.MINOR.PATCH.

MediaForgeCatalog is an internal developer catalog. It is not shipped. Every merged PR that changes the app bumps the version with `scripts/bump-version.sh mediaforgecatalog patch|minor|major`, which also adds 1 to the build number. Docs-only and CI-only PRs don't bump.

## [Unreleased]

## [0.1.1] - 2026-11-30 (build 2)
### Fixed
- UI tests now open the real main window reliably. A shared presenter in MediaForge activates the app and brings the main window forward under `--uitesting` only. Window restore is off for test launches only, and the tests wait for the window by its identifier. The separate test-only catalog window was removed (#67).
- Clicking the Dock icon with no window open now reopens the main window (#67).

## [0.1.0] - 2026-11-26 (build 1)
### Added
- First build of the MediaForgeCatalog developer app: live MediaUI demos and MediaTesting reference pages (#48).
