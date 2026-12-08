import MediaTesting
import XCTest

@MainActor
final class MainWindowPage: BasePage {
    func waitForPreview() {
        app.tables["recast.table"].requireExists(message: "Preview table never showed")
    }

    func renameButton() -> XCUIElement {
        let matches = UITestQuery.identified("recast.rename", in: app, types: [.button])
        return UITestWait.firstExisting(matches, timeout: UITestTimeout.standard) ?? matches[0]
    }

    func requireRenameEnabled() {
        let button = renameButton()
        XCTAssertTrue(button.isEnabled, "Rename button was not enabled")
    }

    func requireRowCount(_ count: Int) {
        let rows = app.tables["recast.table"].tableRows
        let deadline = Date().addingTimeInterval(UITestTimeout.standard)
        while Date() < deadline {
            if rows.count == count {
                return
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        XCTAssertEqual(rows.count, count, "Preview row count was \(rows.count), expected \(count)")
    }
}
