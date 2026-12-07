import MediaTesting
import XCTest

// Originals is a radio group. The old Trash switch is gone.
// Does not open the folder panel.

@MainActor
final class SettingsOriginalsUITests: BaseUITest {
    func testOriginalsRadioGroupDefaultsToFolder() {
        let settings = XCTContext.runActivity(named: "Open Settings") { _ in
            SettingsComponent.open(in: app)
        }

        XCTContext.runActivity(named: "Originals radio group") { _ in
            settings.requireOriginalsChoices()
        }
    }
}
