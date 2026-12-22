import MediaTesting
import XCTest

@MainActor
final class MainWindowPage {
    let app: XCUIApplication

    init(app: XCUIApplication) {
        self.app = app
    }

    private var modePicker: XCUIElement {
        app.descendants(matching: .any)["mkvtemper.mode.picker"]
    }

    private var addFolder: XCUIElement {
        app.buttons["mkvtemper.scan.addFolder"]
    }

    private var addFiles: XCUIElement {
        app.buttons["mkvtemper.scan.addFiles"]
    }

    func requireLaunchChrome() {
        XCTAssertTrue(modePicker.waitForExistence(timeout: 5))
        XCTAssertTrue(addFolder.waitForExistence(timeout: 5))
        XCTAssertTrue(addFiles.waitForExistence(timeout: 5))
    }

    func requireCannedFinishedScan() {
        XCTAssertTrue(staticText("Scan Complete — Issues Found").waitForExistence(timeout: 5))
        for name in ["valid.mkv", "warnings.mkv", "errors.mkv", "failed.mkv"] {
            XCTAssertTrue(staticText(name).waitForExistence(timeout: 5), name)
        }
        for badge in ["Valid", "Warnings", "Errors", "Failed"] {
            XCTAssertTrue(staticText(badge).waitForExistence(timeout: 2), badge)
        }
    }

    func requirePostScanSheetButtons() {
        for identifier in [
            "mkvtemper.postScanSheet.fixErrors",
            "mkvtemper.postScanSheet.fixAll",
            "mkvtemper.postScanSheet.export",
            "mkvtemper.postScanSheet.dismiss"
        ] {
            XCTAssertTrue(app.buttons[identifier].waitForExistence(timeout: 5), identifier)
        }
    }

    func clickFixErrorsOnly() {
        let fixErrors = app.buttons["mkvtemper.postScanSheet.fixErrors"]
        fixErrors.click()
        XCTAssertTrue(fixErrors.waitForNonExistence(timeout: 5))
    }

    func requireWarningsOnlyPostScanSheet() {
        XCTAssertTrue(staticText("Scan Complete — Issues Found").waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["mkvtemper.postScanSheet.fixAll"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["mkvtemper.postScanSheet.fixErrors"].exists)
    }

    func requireFixModeChrome() {
        for identifier in [
            "mkvtemper.fix.outputPicker",
            "mkvtemper.fix.saveBesideToggle",
            "mkvtemper.fix.importScan",
            "mkvtemper.fix.revalidateStale",
            "mkvtemper.fix.start"
        ] {
            XCTAssertTrue(app.descendants(matching: .any)[identifier].waitForExistence(timeout: 5), identifier)
        }
    }

    func dismissPostScanSheet() {
        let dismiss = app.buttons["mkvtemper.postScanSheet.dismiss"]
        dismiss.click()
        XCTAssertTrue(dismiss.waitForNonExistence(timeout: 5))
    }

    func selectRow(named name: String) {
        let row = staticText(name)
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.click()
    }

    func requireInspector(for fileName: String) {
        let missing = staticText("No File Selected")
        XCTAssertFalse(missing.exists)
        XCTAssertTrue(
            app.descendants(matching: .any)["mkvtemper.inspector.diagnostics"].waitForExistence(timeout: 5)
        )
        XCTAssertTrue(staticText(fileName).exists)
    }

    private func staticText(_ value: String) -> XCUIElement {
        app.staticTexts.matchingLabelOrValue(equalTo: value).firstMatch
    }
}
