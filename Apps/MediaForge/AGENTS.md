# MediaForge host

Phase 1 shell for the unified MediaForge app. The Xcode project is `MediaForge` under `App/`. The Swift package lives in `MediaForgeHostKit/` (`Package.swift`, `Sources/`, `Tests/`). The package name is `MediaForgeHostKit` (not `MediaForge`, which is `Packages/MediaForge`). Product: `MediaForgeHostCore`.

`HostState` owns the selected module and one store per module. Detail views are placeholders. Do not embed the existing app views in this phase.

Sandbox is off. Version 0.1.0 (build 1). Change the version only with `scripts/bump-version.sh mediaforge` from the repo root.
