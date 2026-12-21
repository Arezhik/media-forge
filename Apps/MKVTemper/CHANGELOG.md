# Changelog

All notable changes to MKVTemper. Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Versions: [Semantic Versioning](https://semver.org/), MAJOR.MINOR.PATCH.

Every merged PR that changes the app bumps the version with `scripts/bump-version.sh mkvtemper patch|minor|major`, which also adds 1 to the build number. Docs-only and CI-only PRs don't bump.

## [Unreleased]

## [1.0.0] - 2026-12-20 (build 1)
### Added
- First version of MKVTemper. Scan Matroska files with mkvalidator and export a schema v1 report (#167).
