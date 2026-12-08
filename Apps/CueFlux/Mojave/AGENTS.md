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

## Verify on the 2012 Mac Pro (contract §10)

Each check is pending Mac test. The fallback is what to do if that check fails.

| # | Check | Status | Fallback |
|---|---|---|---|
| V1 | Filter Optimizable on-state. With `.pushOnPushOff` on a `.texturedRounded` button: is it clearly recessed or lit, and does the title keep 4.5:1 in light and dark? | pending Mac test | Use the one-segment `NSSegmentedControl` fallback (§3.2). |
| V2 | Alert button row. Are the three Quit-alert buttons one right-aligned row in the order Quit, Cancel, Finish Current File? Does ⌘. cancel the sheet as well as Esc? | pending Mac test | If ⌘. doesn't work, give the Cancel button the key equivalent ⌘. via a hidden menu item or `performKeyEquivalent`. Don't hand-place alert buttons. |
| V3 | Mojave surface colors and contrast. Measure the real window background, table, alternating row, sheet and unfocused selection in light and dark, with Desktop Tinting on; redo the §4 table. | pending Mac test | Adjust `secondaryText`, `warningOrange` or `failureRed` values only; keep the names. |
| V4 | Open Recent for a non-document app. Does File › Open Recent fill from `noteNewRecentDocumentURL`, and does Clear Menu work? | pending Mac test | Build the five-item list by hand from a saved array and bookmarks. |
| V5 | Toolbar fit. At 680 pt do all four buttons fit with the title row clear? Is the gap between groups about 20 pt? Does Filter Optimizable move to the overflow first, with a checkmark? | pending Mac test | Tune the spacer width and `visibilityPriority`. |
| V6 | Header checkbox. Does the checkbox in `NSTableHeaderView` take clicks without sorting? Does it show the mixed dash? | pending Mac test | Draw it in a custom `NSTableHeaderCell` instead. |
| V7 | Dark Mode build. Is the app dark on 10.14 when built with the 10.14 SDK, and do named colors, template glyphs and `NSBox` tints switch live? | pending Mac test | Check `NSRequiresAquaSystemAppearance` and the SDK. |

## Not supported on Mojave

- Debug log export via SwiftUI
- UI tests
