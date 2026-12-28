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
            source.contains("@MainActor\n    func install(on window: NSWindow)"),
            "install must set NSWindow.delegate on the main actor"
        )
        XCTAssertTrue(
            source.contains("@MainActor\n    func closeNow(_ window: NSWindow)"),
            "closeNow must close the window on the main actor"
        )
        XCTAssertTrue(
            source.contains("weak var forward: NSWindowDelegate?"),
            "the previous delegate stays on the proxy and is forwarded"
        )
        XCTAssertFalse(
            source.contains("nonisolated(unsafe)"),
            "forwardingTarget(for:) must return the previous delegate without nonisolated(unsafe)"
        )
    }

    func testWindowWillCloseDoesNotSendTheNotification() throws {
        let source = try Self.uiSource("WindowEvents.swift")
        XCTAssertTrue(
            source.contains("@MainActor\n    func windowWillClose(_ notification: Notification)"),
            "NSWindowDelegate.windowWillClose is main-actor isolated, so the override must be too"
        )
        let marker = "func windowWillClose(_ notification: Notification)"
        guard let start = source.range(of: marker) else {
            XCTFail("missing windowWillClose")
            return
        }
        let rest = source[start.upperBound...]
        guard let bodyEnd = rest.range(of: "\n    }\n") else {
            XCTFail("missing windowWillClose body")
            return
        }
        let body = String(rest[..<bodyEnd.lowerBound])
        XCTAssertFalse(
            body.contains("MainActor.assumeIsolated"),
            "windowWillClose must not hop, so Notification never crosses into assumeIsolated"
        )
        XCTAssertFalse(
            body.contains("nonisolated(unsafe)"),
            "windowWillClose must not suppress isolation"
        )
        guard let onClose = body.range(of: "onClose()"),
              let forward = body.range(of: "forward?.windowWillClose?(notification)") else {
            XCTFail("windowWillClose must call onClose() and forward the same notification")
            return
        }
        XCTAssertLessThan(
            onClose.lowerBound,
            forward.lowerBound,
            "onClose runs before the previous delegate, same order as before"
        )
    }

    func testWindowShouldCloseIsMainActorWithoutAHop() throws {
        let source = try Self.uiSource("WindowEvents.swift")
        XCTAssertFalse(
            source.contains("nonisolated func windowShouldClose"),
            "NSWindowDelegate.windowShouldClose is main-actor isolated, so the override must not stay nonisolated"
        )
        XCTAssertTrue(
            source.contains("@MainActor\n    func windowShouldClose(_ sender: NSWindow) -> Bool"),
            "windowShouldClose must be a main-actor override, same as windowWillClose"
        )
        let marker = "func windowShouldClose(_ sender: NSWindow) -> Bool"
        guard let start = source.range(of: marker) else {
            XCTFail("missing windowShouldClose")
            return
        }
        let rest = source[start.upperBound...]
        guard let bodyEnd = rest.range(of: "\n    }\n") else {
            XCTFail("missing windowShouldClose body")
            return
        }
        let body = String(rest[..<bodyEnd.lowerBound])
        XCTAssertFalse(
            body.contains("MainActor.assumeIsolated"),
            "windowShouldClose must not hop through MainActor.assumeIsolated"
        )
        XCTAssertFalse(
            body.contains("nonisolated(unsafe)"),
            "windowShouldClose must not suppress isolation"
        )
        guard let allowCheck = body.range(of: "if allowClose"),
              let reset = body.range(of: "allowClose = false"),
              let allowReturn = body.range(of: "return true"),
              let ask = body.range(of: "return shouldClose(sender)") else {
            XCTFail("windowShouldClose must keep the allowClose bypass, then shouldClose(sender)")
            return
        }
        XCTAssertLessThan(allowCheck.lowerBound, reset.lowerBound, "allowClose is checked before it is cleared")
        XCTAssertLessThan(reset.lowerBound, allowReturn.lowerBound, "a bypass close returns true after clearing allowClose")
        XCTAssertLessThan(allowReturn.lowerBound, ask.lowerBound, "shouldClose(sender) runs only when allowClose is false")
    }

    func testKeyMonitorsAreRemovedOnTheMainActor() throws {
        let source = try Self.uiSource("AppModel.swift")
        XCTAssertFalse(
            source.contains("\n    deinit {"),
            "a nonisolated deinit must not read the event monitors"
        )
        XCTAssertTrue(
            source.contains("isolated deinit"),
            "monitor cleanup runs in an isolated deinit on the main actor"
        )
        XCTAssertTrue(
            source.contains("func removeKeyMonitors()"),
            "Esc and Option monitors share one main-actor cleanup"
        )
        guard let term = source.range(of: "func willTerminate()") else {
            XCTFail("missing willTerminate")
            return
        }
        let after = source[term.upperBound...]
        let body: String
        if let end = after.range(of: "\n    // MARK:") {
            body = String(after[..<end.lowerBound])
        } else {
            body = String(after.prefix(600))
        }
        XCTAssertTrue(body.contains("removeKeyMonitors()"), "termination removes both monitors")
        XCTAssertFalse(
            body.contains("removeMonitor"),
            "willTerminate must not remove one monitor on its own"
        )
        XCTAssertEqual(
            source.components(separatedBy: "NSEvent.removeMonitor").count - 1,
            2,
            "each monitor is removed once, inside removeKeyMonitors"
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
