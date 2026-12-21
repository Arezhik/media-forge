import MediaTesting
import XCTest

// Launch, fixture setup, and teardown live on MediaTesting.BaseUITest.
// That base replaces launch arguments with `--uitesting` only. A canned scan
// needs a second argument, so this subclass relaunches when extras are set.
// Tests subclass this type. They do not override setUp or call app.launch().

@MainActor
class BaseUITest: MediaTesting.BaseUITest {
    override var mainWindowIdentifier: String { "mkvtemper.window" }

    /// Arguments appended after `--uitesting`.
    var extraLaunchArguments: [String] { [] }

    override func launchEnvironment(for fixtures: UITestFixtureBuilder) -> [String: String] {
        [:]
    }

    override func setUp() async throws {
        try await super.setUp()
        let extras = extraLaunchArguments
        guard !extras.isEmpty else { return }
        app.terminate()
        app.launchArguments = ["--uitesting"] + extras
        app.launch()
        app.activate()
        waitForMainWindow(timeout: 10)
    }
}
