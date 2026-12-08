# XCUITest layout

Smoke checks for `RecastUITests`. Tests stay thin. `MainWindowPage` owns the locators.

Every UI test lives in `Tests/` and subclasses this app's `BaseUITest`. Do not override `setUp`, `setUpWithError`, or `tearDown`. Do not call `app.launch()`.

## Launch

`BaseUITest` launches with `--uitesting` only. Do not add `-ApplePersistenceIgnoreState YES`. Combined with `--uitesting` it suppresses the SwiftUI main window. `applicationSupportsSecureRestorableState` is not what turns restoration off. Under `--uitesting` the main scene uses `restorationBehavior(.disabled)` and `defaultLaunchBehavior(.presented)`. A normal launch still restores.

This app's `BaseUITest` sets `mainWindowIdentifier` to `recast.main`. The root view stamps that id with `.uiTestWindowID`. After `launch()`, the shared base waits until the app is in the foreground, calls `activate()`, then waits for that window.

If a window still does not appear after upgrading, delete `~/Library/Saved Application State/com.arezhik.Recast.savedState` once and run the test again.

The app reads `UITEST_SOURCE_DIR` and `UITEST_TARGET_DIR`. `launchEnvironment` sets `UITEST_SOURCE_DIR` to `fixtures.input` and `UITEST_TARGET_DIR` to `fixtures.output`.
