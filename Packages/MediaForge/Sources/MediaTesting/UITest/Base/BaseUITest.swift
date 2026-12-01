#if canImport(XCTest) && os(macOS)
import XCTest

// Base fixture for every app UI test.
// Launch arguments are `--uitesting` only. Do not add `-ApplePersistenceIgnoreState YES`:
// together with `--uitesting` it suppresses the SwiftUI main window.
// The class is `@MainActor` because it owns `XCUIApplication`.
// Synchronous `setUp` is nonisolated on XCTestCase, so this overrides the async one.

/// Launches the app under test against a fresh `UITestFixtureBuilder` root.
@MainActor
open class BaseUITest: XCTestCase {
    public private(set) var app: XCUIApplication!
    public private(set) var fixtures: UITestFixtureBuilder!

    /// Accessibility identifier of the main window. Each app's `BaseUITest` overrides this.
    open var mainWindowIdentifier: String { "" }

    open override func setUp() async throws {
        continueAfterFailure = false
        fixtures = try UITestFixtures.make()
        try await prepareFixtures()
        let application = XCUIApplication()
        // Replace, do not append. The only argument is `--uitesting`.
        application.launchArguments = ["--uitesting"]
        application.launchEnvironment = launchEnvironment(for: fixtures)
        application.launch()
        app = application
        UITestSession.mainWindowIdentifier = mainWindowIdentifier
        let foreground = application.wait(for: .runningForeground, timeout: 10)
        XCTAssertTrue(foreground, "The app did not reach the foreground")
        guard foreground else { return }
        application.activate()
        waitForMainWindow(timeout: 10)
    }

    open override func tearDown() async throws {
        app?.terminate()
        UITestFixtures.cleanup(fixtures)
        fixtures = nil
        app = nil
        UITestSession.mainWindowIdentifier = ""
    }

    /// Polls the main window. An empty `mainWindowIdentifier` waits on
    /// `app.windows.firstMatch` instead of `app.windows[""]`. On timeout, fails
    /// once with the window count, titles, identifiers, and app state.
    public func waitForMainWindow(timeout: TimeInterval) {
        let identifier = mainWindowIdentifier
        let window = identifier.isEmpty ? app.windows.firstMatch : app.windows[identifier]
        if window.waitForExistence(timeout: timeout) {
            return
        }
        let windows = app.windows.allElementsBoundByIndex
        let titles = windows.map { $0.title.isEmpty ? "-" : $0.title }
        let identifiers = windows.map { $0.identifier.isEmpty ? "-" : $0.identifier }
        let lookedFor = identifier.isEmpty ? "the first window (mainWindowIdentifier is empty)" : identifier
        XCTFail(
            "Main window \(lookedFor) did not appear. state=\(app.state) count=\(windows.count) titles=\(titles) identifiers=\(identifiers)"
        )
    }

    /// Seed files before launch. The base does not create any.
    /// Do not launch the app here, and do not override `setUp`.
    open func prepareFixtures() async throws {}

    /// App-specific `UITEST_*` keys. The default is MKVForge (source, output, video, audio).
    /// MP4SubRip and PGS2SRT override this and return `UITestFixtures.inputOutputEnvironment(for:)`.
    open func launchEnvironment(for fixtures: UITestFixtureBuilder) -> [String: String] {
        UITestFixtures.mkvForgeEnvironment(for: fixtures)
    }
}
#endif
