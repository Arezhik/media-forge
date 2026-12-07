# XCUITest layout

Playwright-style page objects for `CueFluxUITests`. Tests stay thin. Screens and regions own the locators.

Every UI test lives in `Tests/` and subclasses this app's `BaseUITest`. `UITestFixtureBuilder` lives in MediaTesting.

```
App/CueFluxUITests/
├── README.md
├── Tests/
├── Pages/
├── Components/
└── Base/
```

## Shared in MediaTesting

`import MediaTesting`. Shared types compile only on macOS with XCTest. This app's `BaseUITest` subclasses `MediaTesting.BaseUITest`. The empty-window smoke does not set `UITEST_INPUT_DIR`. Do not copy the shared files into the app.

## Adding a test

From `Apps/CueFlux`, run `./scripts/scaffold-xcuitest.sh <FlowName>` when that script exists. Otherwise add `Tests/<Flow>UITests.swift` by hand. The new file subclasses this `BaseUITest`, overrides `prepareFixtures() async throws` when it needs files, and does not override `setUp` or call `app.launch()`. Put locators on a page or component. Do not open the folder panel in a smoke: that panel is not part of the app window.

## Launch

`BaseUITest` launches with `--uitesting` only. Do not add `-ApplePersistenceIgnoreState YES`. Combined with `--uitesting` it suppresses the SwiftUI main window. Under `--uitesting` the main scene uses `restorationBehavior(.disabled)` and `defaultLaunchBehavior(.presented)`. A normal launch still restores.

This app's `BaseUITest` sets `mainWindowIdentifier` to `com.arezhik.CueFlux.main`. The root view stamps that id with `.uiTestWindowID`. After `launch()`, the shared base waits until the app is in the foreground, calls `activate()`, then waits for that window.

Only `BaseUITest` overrides `setUp`. A test overrides `prepareFixtures() async throws`. Do not call `app.launch()` in a test. Do not override `tearDown`.

An empty launch shows “Choose a Folder to Scan”. Scan stays disabled. Optimize Now shows and stays disabled. The Filter Optimizable button shows and stays disabled. There is no path strip.

## Accessibility identifiers

| Identifier | What |
| --- | --- |
| `cueflux.emptyState` | No folder chosen |
| `cueflux.readyState` | Folder chosen, not scanned |
| `cueflux.toolbar.chooseFolder` | Choose Folder… |
| `cueflux.toolbar.scan` | Scan, or Stop while a scan is running |
| `cueflux.toolbar.optimizable` | Filter Optimizable |
| `cueflux.table` | Results table |
| `cueflux.table.name` | File name |
| `cueflux.table.folder` | Folder |
| `cueflux.table.size` | Size |
| `cueflux.table.cues` | Cues status |
| `cueflux.footer.summary` | Footer sentence |
| `cueflux.footer.progress` | Scan progress |
| `cueflux.settings.scanChildFolders` | Scan child folders |
| `cueflux.banner.warning` | Scan stopped |

## Tests

`MainWindowSmokeUITests` checks the empty state, an enabled Choose Folder button, a disabled Scan button, a disabled Optimize Now button, a disabled Optimizable toggle, and no path strip. `SettingsOriginalsUITests` checks the Originals radio group.

Edge cases stay in `CueFluxCoreTests`.
