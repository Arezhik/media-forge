import XCTest
@testable import MediaCore

final class UITestingWindowPolicyTests: XCTestCase {
    func testNoWindowsAsksToOpen() {
        let decision = UITestingWindowPolicy.decide(windows: [], attempt: 0, elapsed: 0)
        XCTAssertEqual(decision, .open)
    }

    func testOnlySettingsVisibleAsksToOpen() {
        let settings = UITestingWindowPolicy.WindowSnapshot(isMain: false, isVisible: true, isKey: true)
        let decision = UITestingWindowPolicy.decide(windows: [settings], attempt: 1, elapsed: 0.15)
        XCTAssertEqual(decision, .open)
        XCTAssertNotEqual(decision, .done)
    }

    func testMainWindowHiddenOrdersFront() {
        let main = UITestingWindowPolicy.WindowSnapshot(isMain: true, isVisible: false, isKey: false)
        let decision = UITestingWindowPolicy.decide(windows: [main], attempt: 2, elapsed: 0.3)
        XCTAssertEqual(decision, .orderFront)
    }

    func testMainWindowVisibleButNotKeyOrdersFront() {
        let main = UITestingWindowPolicy.WindowSnapshot(isMain: true, isVisible: true, isKey: false)
        let decision = UITestingWindowPolicy.decide(windows: [main], attempt: 1, elapsed: 0.15)
        XCTAssertEqual(decision, .orderFront)
    }

    func testMainWindowVisibleAndKeyIsDone() {
        let main = UITestingWindowPolicy.WindowSnapshot(isMain: true, isVisible: true, isKey: true)
        let settings = UITestingWindowPolicy.WindowSnapshot(isMain: false, isVisible: true, isKey: false)
        let decision = UITestingWindowPolicy.decide(windows: [settings, main], attempt: 3, elapsed: 0.45)
        XCTAssertEqual(decision, .done)
    }

    func testPastTheDeadlineGivesUp() {
        let decision = UITestingWindowPolicy.decide(
            windows: [],
            attempt: 0,
            elapsed: UITestingWindowPolicy.deadlineSeconds
        )
        XCTAssertEqual(decision, .giveUp)
    }

    func testArgumentsWithoutUITestingAreInactive() {
        XCTAssertFalse(UITestLaunch.isActive(arguments: []))
        XCTAssertFalse(UITestLaunch.isActive(arguments: ["-ApplePersistenceIgnoreState", "YES"]))
        XCTAssertTrue(UITestLaunch.isActive(arguments: [UITestLaunch.argument]))
        XCTAssertEqual(UITestLaunch.argument, "--uitesting")
        XCTAssertEqual(UITestLaunch.Key.inputDirectory, "UITEST_INPUT_DIR")
        XCTAssertEqual(UITestLaunch.Key.outputDirectory, "UITEST_OUTPUT_DIR")
        XCTAssertEqual(UITestLaunch.Key.sourceDirectory, "UITEST_SOURCE_DIR")
        XCTAssertEqual(UITestLaunch.Key.videoDirectory, "UITEST_VIDEO_DIR")
        XCTAssertEqual(UITestLaunch.Key.audioDirectory, "UITEST_AUDIO_DIR")
    }
}
