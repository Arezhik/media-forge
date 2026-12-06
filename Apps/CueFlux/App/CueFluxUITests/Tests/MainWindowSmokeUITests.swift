import MediaTesting
import XCTest

// No folder is chosen. Scan stays off. Phase 1 has no Optimize item and no checkbox column.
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

        XCTContext.runActivity(named: "Phase 1 has no Optimize item or checkbox column") { _ in
            XCTAssertFalse(page.optimizeButton().exists)
            XCTAssertFalse(page.tableCheckbox().exists)
        }
    }
}
