import XCTest

/// MKVForgeUI is macOS-only, so Linux tests cannot import it.
/// These checks lock the strict-concurrency shape that the macOS `swift test` job compiles (#212).
final class MKVForgeUIConcurrencyContractTests: XCTestCase {
    func testNoNonisolatedObjectWillChangeStoredPublisher() throws {
        let source = try Self.uiSource("AppModel.swift")
        XCTAssertFalse(
            source.contains("nonisolated let objectWillChange"),
            "CommandState and AppModel must not store a nonisolated ObservableObjectPublisher"
        )
        XCTAssertFalse(
            source.contains("@preconcurrency import Combine"),
            "Combine does not need a preconcurrency import once the stored publisher is gone"
        )
    }

    func testUITestingLaunchDefaultsIsNotAStoredStatic() throws {
        let source = try Self.uiSource("UITestingLaunch.swift")
        XCTAssertFalse(
            source.contains("static let defaults"),
            "UserDefaults must not be a shared stored static"
        )
        XCTAssertTrue(
            source.contains("static var defaults"),
            "UITestingLaunch.defaults should be a computed property"
        )
    }

    func testSafeWindowDelegateProxyIsMainActorIsolated() throws {
        let source = try Self.uiSource("WindowEvents.swift")
        XCTAssertTrue(
            source.contains("@MainActor\nfinal class SafeWindowDelegateProxy"),
            "SafeWindowDelegateProxy must install the delegate and close the window on the main actor"
        )
    }

    func testNotificationWorkDoesNotCaptureTheCenterInASendableCallback() throws {
        let source = try Self.uiSource("AppModel.swift")
        XCTAssertFalse(
            source.contains("center.requestAuthorization"),
            "requestAuthorization must not run in a callback that captures UNUserNotificationCenter"
        )
        XCTAssertFalse(
            source.contains("center.add("),
            "add must not run in a callback that captures UNUserNotificationCenter"
        )
        XCTAssertFalse(
            source.contains("@preconcurrency import UserNotifications"),
            "UserNotifications does not need a preconcurrency import once the center is not captured"
        )
    }

    private static func uiSource(_ name: String) throws -> String {
        let here = URL(fileURLWithPath: #filePath)
        let appRoot = here
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let url = appRoot
            .appendingPathComponent("Sources")
            .appendingPathComponent("MKVForgeUI")
            .appendingPathComponent(name)
        return try String(contentsOf: url, encoding: .utf8)
    }
}
