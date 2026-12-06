import MediaTesting
import XCTest

// App hook for CueFlux's launch environment.
// Launch, fixture setup, and teardown live on MediaTesting.BaseUITest.
// Tests subclass this type. They do not override setUp or call app.launch().

/// CueFlux UI tests. The empty launch does not choose a folder.
@MainActor
class BaseUITest: MediaTesting.BaseUITest {
    override var mainWindowIdentifier: String { "com.arezhik.CueFlux.main" }

    override func launchEnvironment(for fixtures: UITestFixtureBuilder) -> [String: String] {
        [:]
    }
}
