import XCTest
import MediaTesting

/// The skipped-drop warning. Identifier `skippedDropBanner` is on the message.
/// Dismiss is `skippedDropBannerDismiss`. The info banner stays `intakeBanner`.
@MainActor
final class SkippedDropBannerComponent {
    let app: XCUIApplication

    init(app: XCUIApplication) {
        self.app = app
    }

    var banner: XCUIElement {
        app.queueWindow.staticTexts["skippedDropBanner"]
    }

    var dismiss: XCUIElement {
        app.queueWindow.buttons["skippedDropBannerDismiss"]
    }

    func assertAbsent(
        timeout: TimeInterval = UITestTimeout.standard,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let gone = UITestPoll.until(timeout) {
            !banner.exists && !dismiss.exists
        }
        XCTAssertTrue(gone, "The skipped-drop banner was showing", file: file, line: line)
    }
}
