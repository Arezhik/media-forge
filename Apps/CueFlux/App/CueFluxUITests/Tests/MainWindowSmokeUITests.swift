import MediaTesting
import XCTest

// No folder is chosen. Scan stays off. Optimize Now is in the toolbar but disabled until a row is checked.
// The Optimizable toggle is disabled. There is no path strip.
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

        XCTContext.runActivity(named: "Optimize Now shows, disabled with nothing checked") { _ in
            XCTAssertTrue(page.optimizeButton().exists, "Optimize Now never showed up")
            XCTAssertFalse(page.optimizeButton().isEnabled, "Optimize Now was enabled with nothing checked")
        }

        XCTContext.runActivity(named: "Optimizable toggle shows, disabled with no folder") { _ in
            let toggle = page.optimizableToggle()
            XCTAssertTrue(toggle.exists, "Optimizable toggle never showed up")
            XCTAssertFalse(toggle.isEnabled, "Optimizable toggle was enabled with no folder")
        }

        XCTContext.runActivity(named: "No path strip without a folder") { _ in
            XCTAssertFalse(page.pathStrip().exists, "Path strip showed up with no folder")
        }
    }
}
