import MediaTesting
import XCTest

// Thin test. Launch, fixtures, and teardown live on BaseUITest.
// Do not override setUp, setUpWithError, or tearDown.
// Do not construct XCUIApplication in this file.
// Do not add the persistence-ignore-state launch flag. Combined with --uitesting it suppresses the main window.
//
// Locators live in Pages/ and Components/. Do not query XCUIElement here.

@MainActor
final class QueueWindowChromeUITests: BaseUITest {
    override func prepareFixtures() async throws {
        // Seed files before launch. This window smoke needs none.
    }

    func testQueueWindowChromeCriticalPath() throws {
        let page = MainWindowPage(app: app)

        XCTContext.runActivity(named: "Hint-only header and empty drop") { _ in
            page.waitForDropScreen()
            page.assertToolbar("Cancel All", enabled: false)
            page.assertToolbar("Clear Finished", enabled: false)
            page.toolbarButton(exact: "Settings…").requireExists(
                timeout: UITestTimeout.standard,
                message: "The Settings button never showed up"
            )
        }

        XCTContext.runActivity(named: "Footer keeps the summary and omits Export Debug Log") { _ in
            page.footer.requireSummary(containing: "English")
            page.requireText("The .srt is written next to the file unless Settings says otherwise.")
            page.assertFooterOmitsExportDebugLog()
        }

        XCTContext.runActivity(named: "Toolbar commands stay in the menus") { _ in
            page.assertToolbarCommandsInMenus()
        }
    }
}

// A failed row is removable: hover ✕, no small Cancel. A real .sup would start OCR.
@MainActor
final class QueueRowActionsUITests: BaseUITest {
    override func prepareFixtures() async throws {
        try fixtures.createDummyFile(in: fixtures.input, named: "sample.sup")
    }

    func testFinishedRowShowsHoverRemoveNotCancel() {
        let page = MainWindowPage(app: app)

        XCTContext.runActivity(named: "Failed row settles") { _ in
            page.waitUntilLoaded()
            page.queue.requireName("sample.sup")
            page.queue.requireStatus(containing: "The PGS file is empty.")
        }

        XCTContext.runActivity(named: "Removable row uses the hover remove control") { _ in
            page.queue.assertRemovableRowUsesHoverRemove(named: "sample.sup")
            page.assertToolbar("Cancel All", enabled: false)
        }
    }
}
