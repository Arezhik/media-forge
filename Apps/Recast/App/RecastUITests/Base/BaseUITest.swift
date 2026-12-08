import MediaTesting
import XCTest

// App hook for Recast's launch environment.
// Launch, fixture setup, and teardown live on MediaTesting.BaseUITest.
// This subclass points the app at the fixture source and target folders.
// Tests subclass this type. They do not override setUp or call app.launch().

@MainActor
class BaseUITest: MediaTesting.BaseUITest {
    override var mainWindowIdentifier: String { "recast.main" }

    override func launchEnvironment(for fixtures: UITestFixtureBuilder) -> [String: String] {
        [
            "UITEST_SOURCE_DIR": fixtures.input.path,
            "UITEST_TARGET_DIR": fixtures.output.path,
        ]
    }
}
