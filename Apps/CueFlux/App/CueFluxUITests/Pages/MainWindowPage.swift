import MediaTesting
import XCTest

// Page: the one CueFlux window. Empty until a folder is chosen.
// The window root is `app.windows["com.arezhik.CueFlux.main"]`.
// These tests do not open the folder panel.

/// The CueFlux main window.
@MainActor
final class MainWindowPage: MediaTesting.MainWindowPage {
    func waitForMainWindow(timeout: TimeInterval = UITestTimeout.standard) {
        waitUntilLoaded(timeout: timeout)
        requireText("Choose a Folder to Scan", timeout: timeout)
    }

    func requireText(
        _ text: String,
        timeout: TimeInterval = UITestTimeout.standard,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let exact = root.staticTexts.matchingLabelOrValue(equalTo: text).firstMatch
        let partial = root.staticTexts.matchingLabelOrValue(containing: text).firstMatch
        guard UITestWait.firstExisting([exact, partial], timeout: timeout) != nil else {
            XCTFail("Text '\(text)' never showed up", file: file, line: line)
            return
        }
    }

    func chooseFolderButton() -> XCUIElement {
        let identified = root.buttons["cueflux.toolbar.chooseFolder"]
        if identified.waitForExistence(timeout: UITestTimeout.short) {
            return identified
        }
        return toolbarButton(prefix: "Choose Folder")
    }

    func scanButton() -> XCUIElement {
        let identified = root.buttons["cueflux.toolbar.scan"]
        if identified.waitForExistence(timeout: UITestTimeout.short) {
            return identified
        }
        return toolbarButton(prefix: "Scan")
    }

    /// Toolbar Optimize Now. The identifier stays `cueflux.toolbar.optimize`.
    func optimizeButton() -> XCUIElement {
        root.buttons["cueflux.toolbar.optimize"]
    }

    /// Optimizable filter. `Toggle` with `.button` style is a button. A checkbox or switch is the fallback role.
    func optimizableToggle() -> XCUIElement {
        let button = root.buttons["cueflux.toolbar.optimizable"]
        if button.exists { return button }
        let checkbox = root.checkBoxes["cueflux.toolbar.optimizable"]
        if checkbox.exists { return checkbox }
        let toggle = root.switches["cueflux.toolbar.optimizable"]
        if toggle.exists { return toggle }
        return button
    }

    /// Folder path under the toolbar. Absent until a folder is chosen.
    func pathStrip() -> XCUIElement {
        root.otherElements["cueflux.pathStrip"]
    }

    /// Header checkbox for every optimizable file. Identifier `cueflux.table.headerCheckbox`.
    func headerCheckbox() -> XCUIElement {
        root.buttons["cueflux.table.headerCheckbox"]
    }

    /// Phase 1 has no checkbox column. Later phases add `cueflux.table.checkbox`.
    func tableCheckbox() -> XCUIElement {
        root.checkBoxes["cueflux.table.checkbox"]
    }
}
