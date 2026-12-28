# Apps

Each app keeps its own package, XcodeGen project, version, build number, and tag.

- `Apps/MKVForge` — MKV Forge (macOS 15). Version 0.8.2 (build 11). Workflow: `.github/workflows/mkvforge.yml`. Tags: `mkvforge-vX.Y.Z`.
- `Apps/MP4SubRip` — MP4SubRip (macOS 15). Version 0.8.1 (build 11). Workflow: `.github/workflows/mp4subrip.yml`. Tags: `mp4subrip-vX.Y.Z`.
- `Apps/PGS2SRT` — PGS2SRT (macOS 15). Version 0.3.1 (build 8). Workflow: `.github/workflows/pgs2srt.yml`. Tags: `pgs2srt-vX.Y.Z`.
- `Apps/CueFlux` — CueFlux (macOS 15). Version 1.0.0 (build 1). Workflow: `.github/workflows/cueflux.yml`. Tags: `cueflux-vX.Y.Z`.
- `Apps/MediaForgeCatalog` — MediaForgeCatalog (macOS 15). Internal developer catalog. Not shipped and not released. Version 0.1.0 (build 1). Workflow: `.github/workflows/mediaforgecatalog.yml`.
- `Apps/MediaForge` — MediaForge host (macOS 15). Phase 1 shell. Swift package `MediaForgeHostKit` lives in `Apps/MediaForge/MediaForgeHostKit` (the app project stays in `Apps/MediaForge/App`). Version 0.1.0 (build 1). Workflow: `.github/workflows/mediaforge.yml`. Tags: `mediaforge-vX.Y.Z`.
