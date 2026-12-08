# CueFlux Mojave

Intel-only app for macOS 10.14. Target `CueFluxMojave`, bundle `com.arezhik.CueFlux.Mojave`, core module `CueFluxMojaveCore`.

## APIs

- Use only macOS 10.14 APIs. No SwiftUI and no symbols newer than 10.14.
- Do not import MediaForge, MediaCore, MediaUI, or MediaTesting.
- Keep `MACOSX_DEPLOYMENT_TARGET` at 10.14 and `ARCHS` at `x86_64`.
- `App/` is the AppKit shell. A later stage builds the real window.

## Checks

- Run `bash Apps/CueFlux/Mojave/scripts/check-mojave-apis.sh` from the repo root.
- Run `./scripts/verify-linux.sh cueflux`. It runs XcodeGen for `Apps/CueFlux/Mojave/App/project.yml`.
- Never hand-edit `project.pbxproj`. Change `project.yml` and regenerate with that verify script.
