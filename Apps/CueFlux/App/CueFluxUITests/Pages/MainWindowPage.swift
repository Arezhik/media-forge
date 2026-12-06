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

    /// Phase 1 has no Optimize toolbar item. Later phases add `cueflux.toolbar.optimize`.
    func optimizeButton() -> XCUIElement {
        root.buttons["cueflux.toolbar.optimize"]
    }

    /// Phase 1 has no checkbox column. Later phases add `cueflux.table.checkbox`.
    func tableCheckbox() -> XCUIElement {
        root.checkBoxes["cueflux.table.checkbox"]
    }
}
