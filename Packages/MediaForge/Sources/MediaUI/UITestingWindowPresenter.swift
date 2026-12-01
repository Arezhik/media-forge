#if canImport(AppKit)
import AppKit
import MediaCore

/// Shows the real main window under `--uitesting`, and reopens it on a Dock click.
///
/// `prepareForLaunch()` runs from `applicationWillFinishLaunching` and does nothing
/// unless `--uitesting` is set. `start` runs from `applicationDidFinishLaunching`
/// and does the same. The reopen helper is the one path that also runs for a
/// normal launch: a Dock click with no visible window asks SwiftUI to open the
/// main scene again.
///
/// The opener is captured from `Commands` (it exists when every window is closed)
/// or from `UITestOpenWindowCapture` in the Settings scene. If that capture is
/// still empty, the File menu's New Window item is performed. A second hosted
/// `NSWindow` is not used.
@MainActor
public enum UITestingWindowPresenter {
    private static var rememberedOpen: (@MainActor () -> Void)?
    private static var loop: LaunchLoop?

    /// Stores the SwiftUI `openWindow` call for the main scene.
    /// Safe to call again. The latest capture wins.
    public static func rememberOpenMainWindow(_ body: @escaping @MainActor () -> Void) {
        rememberedOpen = body
    }

    /// Opens the main scene. Uses the captured `openWindow`, then the New Window menu item.
    @discardableResult
    public static func openRememberedMainWindow() -> Bool {
        if let rememberedOpen {
            DebugLog.shared.record(.lifecycle, "UI test window open via captured openWindow")
            rememberedOpen()
            return true
        }
        if performNewWindowMenuItem() {
            DebugLog.shared.record(.lifecycle, "UI test window open via New Window menu")
            return true
        }
        DebugLog.shared.record(.lifecycle, "UI test window open failed: no capture and no New Window item", isWarning: true)
        return false
    }

    /// Under `--uitesting` only: turn off window restore and animations, and become a regular app.
    /// A normal launch does not change the activation policy.
    public static func prepareForLaunch() {
        guard UITestLaunch.isActive else { return }
        // `register` does not override a value already saved on this Mac.
        // The argument domain is volatile, searched first, and never written to disk,
        // so these keys apply only for this UI-test process.
        let keys: [String: Any] = [
            "NSQuitAlwaysKeepsWindows": false,
            "NSAutomaticWindowAnimationsEnabled": false,
        ]
        UserDefaults.standard.register(defaults: keys)
        let domainName = UserDefaults.argumentDomain
        var domain = UserDefaults.standard.volatileDomain(forName: domainName)
        domain.merge(keys) { _, new in new }
        // `setVolatileDomain` raises when the domain already exists. The argument
        // domain is always present, so remove it and write the merged dictionary back.
        UserDefaults.standard.removeVolatileDomain(forName: domainName)
        UserDefaults.standard.setVolatileDomain(domain, forName: domainName)
        _ = NSApp.setActivationPolicy(.regular)
    }

    /// Under `--uitesting` only. Polls for about 10 seconds. Never closes a window.
    ///
    /// `defaultSize` is the scene's `defaultSize`, placed at the top-left of the
    /// main screen when the identified window has to come forward.
    public static func start(
        mainWindowID: String,
        defaultSize: CGSize,
        openMainWindow: @escaping @MainActor () -> Void
    ) {
        guard UITestLaunch.isActive else { return }
        loop?.stop()
        let loop = LaunchLoop(
            mainWindowID: mainWindowID,
            defaultSize: defaultSize,
            openMainWindow: openMainWindow
        )
        self.loop = loop
        loop.tick()
    }

    /// Dock click. When nothing is visible, reopen the main window.
    /// Returns false after this helper opens it, so AppKit does not open a second one.
    public static func applicationShouldHandleReopen(hasVisibleWindows: Bool) -> Bool {
        guard !hasVisibleWindows else { return true }
        if openRememberedMainWindow() {
            return false
        }
        return true
    }

    /// File ▸ New Window, which SwiftUI adds for a `WindowGroup`.
    @discardableResult
    public static func performNewWindowMenuItem() -> Bool {
        guard let main = NSApp.mainMenu else { return false }
        for barName in ["File", "Window"] {
            guard let bar = main.item(withTitle: barName), let submenu = bar.submenu else { continue }
            guard let item = submenu.item(withTitle: "New Window"), let action = item.action else { continue }
            NSApp.sendAction(action, to: item.target, from: item)
            return true
        }
        return false
    }

    private static func describe(_ windows: [NSWindow]) -> String {
        let ids = windows.map { $0.identifier?.rawValue ?? "-" }.joined(separator: ",")
        let titles = windows.map { window in
            window.title.isEmpty ? "-" : window.title
        }.joined(separator: ",")
        return "count=\(windows.count) ids=[\(ids)] titles=[\(titles)]"
    }

    @MainActor
    private final class LaunchLoop {
        let mainWindowID: String
        let defaultSize: CGSize
        let openMainWindow: @MainActor () -> Void
        let started = Date()
        var attempt = 0
        var generation = 0
        var lastOpenAttempt = -100
        var stopped = false

        init(mainWindowID: String, defaultSize: CGSize, openMainWindow: @escaping @MainActor () -> Void) {
            self.mainWindowID = mainWindowID
            self.defaultSize = defaultSize
            self.openMainWindow = openMainWindow
        }

        func tick() {
            guard !stopped else { return }
            let elapsed = Date().timeIntervalSince(started)
            let windows = NSApp.windows
            let snapshots = windows.map { window in
                UITestingWindowPolicy.WindowSnapshot(
                    isMain: window.identifier?.rawValue == mainWindowID,
                    isVisible: window.isVisible,
                    isKey: window.isKeyWindow
                )
            }
            let decision = UITestingWindowPolicy.decide(
                windows: snapshots,
                attempt: attempt,
                elapsed: elapsed
            )
            DebugLog.shared.record(
                .lifecycle,
                "UI test window attempt=\(attempt) elapsed=\(String(format: "%.2f", elapsed))s decision=\(decision) \(UITestingWindowPresenter.describe(windows))"
            )
            switch decision {
            case .done:
                markNotRestorable(windows)
                stop()
            case .giveUp:
                DebugLog.shared.record(
                    .lifecycle,
                    "UI test window gave up \(UITestingWindowPresenter.describe(windows))",
                    isWarning: true
                )
                stop()
            case .orderFront:
                orderFront(windows)
                attempt += 1
                schedule()
            case .open:
                requestOpen(windows)
                attempt += 1
                schedule()
            }
        }

        func stop() {
            stopped = true
            generation += 1
            if UITestingWindowPresenter.loop === self {
                UITestingWindowPresenter.loop = nil
            }
        }

        private func schedule() {
            generation += 1
            let token = generation
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 150_000_000)
                guard token == generation, !stopped else { return }
                tick()
            }
        }

        /// A visible window may not have claimed its identifier yet. Wait a few
        /// steps before asking for another, and do not ask on every tick.
        private func requestOpen(_ windows: [NSWindow]) {
            let anyVisible = windows.contains(where: \.isVisible)
            if anyVisible && attempt < 4 {
                return
            }
            if lastOpenAttempt >= 0 && attempt - lastOpenAttempt < 8 {
                return
            }
            lastOpenAttempt = attempt
            openMainWindow()
        }

        private func orderFront(_ windows: [NSWindow]) {
            guard let window = windows.first(where: { $0.identifier?.rawValue == mainWindowID }) else { return }
            window.isRestorable = false
            window.animationBehavior = .none
            if let screen = window.screen ?? NSScreen.main {
                let visible = screen.visibleFrame
                let height = defaultSize.height
                window.setFrame(
                    NSRect(
                        x: visible.minX,
                        y: visible.maxY - height,
                        width: defaultSize.width,
                        height: height
                    ),
                    display: true
                )
            }
            window.makeKeyAndOrderFront(nil)
            NSApp.activate()
        }

        private func markNotRestorable(_ windows: [NSWindow]) {
            guard let window = windows.first(where: { $0.identifier?.rawValue == mainWindowID }) else { return }
            window.isRestorable = false
            window.animationBehavior = .none
        }
    }
}

#if canImport(SwiftUI)
import SwiftUI

/// What `uiTestWindowID` tells the caller after it stamps the hosting window.
public struct UITestWindowClaim: Equatable, Sendable {
    public var hadWindow: Bool
    public var identifierChanged: Bool

    public init(hadWindow: Bool, identifierChanged: Bool) {
        self.hadWindow = hadWindow
        self.identifierChanged = identifierChanged
    }
}

public extension View {
    /// Sets the hosting window's identifier and accessibility identifier to `id`.
    ///
    /// `onClaim` is optional. PGS2SRT passes it through to `IssueDiagnosticLog`.
    func uiTestWindowID(
        _ id: String,
        onClaim: ((UITestWindowClaim) -> Void)? = nil
    ) -> some View {
        background {
            UITestWindowIDAnchor(id: id, onClaim: onClaim)
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// Tiny Settings-scene view. Its `openWindow` is captured even when the caller
/// cannot see `Commands`. A launch with zero windows still needs the `Commands` capture.
public struct UITestOpenWindowCapture: View {
    var sceneID: String
    @Environment(\.openWindow) private var openWindow

    public init(sceneID: String) {
        self.sceneID = sceneID
    }

    public var body: some View {
        let _ = install()
        Color.clear
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
    }

    private func install() {
        let open = openWindow
        let id = sceneID
        UITestingWindowPresenter.rememberOpenMainWindow {
            open(id: id)
        }
    }
}

private struct UITestWindowIDAnchor: NSViewRepresentable {
    var id: String
    var onClaim: ((UITestWindowClaim) -> Void)?

    func makeNSView(context: Context) -> UITestWindowIDView {
        let view = UITestWindowIDView()
        view.windowID = id
        view.onClaim = onClaim
        return view
    }

    func updateNSView(_ view: UITestWindowIDView, context: Context) {
        view.windowID = id
        view.onClaim = onClaim
        view.claim()
    }
}

private final class UITestWindowIDView: NSView {
    var windowID = ""
    var onClaim: ((UITestWindowClaim) -> Void)?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        claim()
    }

    func claim() {
        guard let window else {
            onClaim?(UITestWindowClaim(hadWindow: false, identifierChanged: false))
            return
        }
        let identifier = NSUserInterfaceItemIdentifier(windowID)
        let changed = window.identifier != identifier
        window.identifier = identifier
        window.setAccessibilityIdentifier(windowID)
        onClaim?(UITestWindowClaim(hadWindow: true, identifierChanged: changed))
    }
}
#endif
#endif
