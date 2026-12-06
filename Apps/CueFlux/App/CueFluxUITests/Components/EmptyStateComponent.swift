import MediaTesting
import XCTest

/// The empty window: no folder, no drop hint.
@MainActor
final class EmptyStateComponent {
    private let app: XCUIApplication

    init(app: XCUIApplication) {
        self.app = app
    }

    func requirePresent(timeout: TimeInterval = UITestTimeout.standard, file: StaticString = #filePath, line: UInt = #line) {
        let marker = app.descendants(matching: .any)["cueflux.emptyState"]
        XCTAssertTrue(marker.waitForExistence(timeout: timeout), "Empty state never showed up", file: file, line: line)
    }
}
