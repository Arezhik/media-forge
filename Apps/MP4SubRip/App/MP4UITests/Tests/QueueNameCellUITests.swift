import MediaTesting
import XCTest

// Two dummy .mp4 files are queued on launch. Probe may fail them.
// Extract Subtitles is not clicked. Name cells must render without crashing.

@MainActor
final class QueueNameCellUITests: BaseUITest {
    override func prepareFixtures() async throws {
        try fixtures.createDummyFile(in: fixtures.input, named: "a.mp4")
        try fixtures.createDummyFile(in: fixtures.input, named: "b.mp4")
    }

    func testTwoDummyFilesStayUpAfterProbe() {
        let page = MainWindowPage(app: app)

        XCTContext.runActivity(named: "Both rows appear") { _ in
            page.waitUntilLoaded()
            page.queue.requireName("a.mp4")
            page.queue.requireName("b.mp4")
        }

        XCTContext.runActivity(named: "Probe settles and the app is still running") { _ in
            _ = page.queue.waitForProbe()
            XCTAssertEqual(app.state, .runningForeground)
        }
    }
}
