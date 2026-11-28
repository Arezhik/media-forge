import MediaTesting
import XCTest

// Recognition "Retry if no text is found". Defaults are cleared on launch.
// No media, so nothing converts. Does not override setUp or launch the app.

@MainActor
final class RetryIfNoTextUITests: BaseUITest {
    func testRetryIfNoTextToggleDefaultsOnAndKeepsItsValue() {
        let settings = XCTContext.runActivity(named: "Open Settings") { _ in
            SettingsPage.open(in: app)
        }

        XCTContext.runActivity(named: "Recognition retry is on by default") { _ in
            settings.waitForSettingsChrome()
            settings.selectTab("Recognition")
            settings.requireRetryIfNoText(isOn: true)
        }

        XCTContext.runActivity(named: "Turn retry off") { _ in
            settings.clickRetryIfNoText()
            settings.requireRetryIfNoText(isOn: false)
        }

        XCTContext.runActivity(named: "Leave Recognition and come back") { _ in
            settings.selectTab("General")
            settings.selectTab("Recognition")
            settings.requireRetryIfNoText(isOn: false)
        }

        XCTContext.runActivity(named: "Turn retry back on") { _ in
            settings.clickRetryIfNoText()
            settings.requireRetryIfNoText(isOn: true)
        }
    }
}
