import XCTest

final class LaunchSmokeUITests: BaseUITest {
    func testLaunchSmoke() {
        let page = MainWindowPage(app: app)
        page.requireLaunchChrome()
    }
}

final class CannedScanUITests: BaseUITest {
    override var extraLaunchArguments: [String] { ["--uitest-canned-scan"] }

    func testCannedFinishedScanAndPostScanSheet() {
        let page = MainWindowPage(app: app)
        page.requireCannedFinishedScan()
        page.requirePostScanSheetButtons()
        page.dismissPostScanSheet()
        page.selectRow(named: "errors.mkv")
        page.requireInspector(for: "errors.mkv")
    }
}
