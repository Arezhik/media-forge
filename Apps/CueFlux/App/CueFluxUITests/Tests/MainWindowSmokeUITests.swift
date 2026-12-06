import MediaTesting
import XCTest

// No folder is chosen. Scan stays off. Optimize Selected… is in the toolbar but disabled until a row is checked.
// Does not open the folder panel.

@MainActor
final class MainWindowSmokeUITests: BaseUITest {
    func testEmptyWindowOffersChooseFolderAndDisablesScan() {
        let page = MainWindowPage(app: app)
        let empty = EmptyStateComponent(app: app)

        XCTContext.runActivity(named: "Empty state") { _ in
            page.waitForMainWindow()
            empty.requirePresent()
        }

        XCTContext.runActivity(named: "Choose Folder is available") { _ in
            let choose = page.chooseFolderButton()
            XCTAssertTrue(choose.exists, "Choose Folder never showed up")
            XCTAssertTrue(choose.isEnabled, "Choose Folder was disabled")
        }

        XCTContext.runActivity(named: "Scan stays off until a folder is chosen") { _ in
            let scan = page.scanButton()
            XCTAssertTrue(scan.exists, "Scan never showed up")
            XCTAssertFalse(scan.isEnabled, "Scan was enabled with no folder")
        }

        XCTContext.runActivity(named: "Optimize Selected… shows, disabled with nothing checked") { _ in
            XCTAssertTrue(page.optimizeButton().exists, "Optimize Selected… never showed up")
            XCTAssertFalse(page.optimizeButton().isEnabled, "Optimize Selected… was enabled with nothing checked")
        }
    }
}
