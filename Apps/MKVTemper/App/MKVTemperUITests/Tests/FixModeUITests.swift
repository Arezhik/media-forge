import MediaTesting
import XCTest

final class PostScanHandoffUITests: BaseUITest {
    override var extraLaunchArguments: [String] { ["--uitest-canned-scan"] }

    func testFixErrorsOnlyHandoffSwitchesToFixMode() {
        let page = MainWindowPage(app: app)
        page.requireCannedFinishedScan()
        page.clickFixErrorsOnly()
        page.requireFixModeChrome()
    }
}

final class WarningsOnlyPostScanUITests: BaseUITest {
    override var extraLaunchArguments: [String] { ["--uitest-canned-warnings-only"] }

    func testWarningsOnlySheetOmitsFixErrorsOnly() {
        let page = MainWindowPage(app: app)
        page.requireWarningsOnlyPostScanSheet()
    }
}

final class CannedFixModeUITests: BaseUITest {
    override var extraLaunchArguments: [String] { ["--uitest-canned-fix"] }

    func testFixModeChromeAndStatuses() {
        let page = MainWindowPage(app: app)
        page.requireFixModeChrome()
        for badge in ["Stale", "Missing", "Repaired"] {
            XCTAssertTrue(
                app.staticTexts.matchingLabelOrValue(equalTo: badge).firstMatch.waitForExistence(timeout: 2),
                badge
            )
        }
    }
}
