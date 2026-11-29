import MediaTesting
import XCTest

// Thin test. Launch, fixtures, and teardown live on BaseUITest.
// Do not override setUp, setUpWithError, or tearDown.
// Do not construct XCUIApplication in this file.
// Do not add the persistence-ignore-state launch flag. Combined with --uitesting it suppresses the main window.
//
// Locators live in Pages/ and Components/. Do not query XCUIElement here.

@MainActor
final class MenuBarUITests: BaseUITest {
    override func prepareFixtures() async throws {
        // Seed files before launch. This window smoke needs none.
    }

    func testMenuBarCriticalPath() throws {
        let page = MainWindowPage(app: app)

        XCTContext.runActivity(named: "Main window appears") { _ in
            page.waitForDropScreen()
        }
    }
}
