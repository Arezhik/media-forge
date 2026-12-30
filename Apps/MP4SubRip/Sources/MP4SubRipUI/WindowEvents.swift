import AppKit
import MediaCore
import SwiftUI

// Queue window notifications. Attach with `.background { WindowEvents(name: "Queue") }`.
// This observes minimize, restore, key, and close and never replaces the window's
// delegate, so it cannot break what SwiftUI's own delegate does.

/// Attach with `.background { WindowEvents(name: "Queue") }`.
public struct WindowEvents: NSViewRepresentable {
    public var name: String

    public init(name: String) {
        self.name = name
    }

    public func makeNSView(context: Context) -> WindowEventsView {
        let view = WindowEventsView()
        view.name = name
        return view
    }

    public func updateNSView(_ view: WindowEventsView, context: Context) {
        view.name = name
    }
}

public final class WindowEventsView: NSView {
    public var name = "window"
    private var tokens: [NSObjectProtocol] = []
    private weak var observed: NSWindow?

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window !== observed else { return }
        // Leaving a window (window == nil) also stops the old observers, so no deinit is needed.
        stopObserving()
        guard let window else { return }
        observed = window
        let events: [(Notification.Name, String)] = [
            (NSWindow.didBecomeKeyNotification, "became key"),
            (NSWindow.didMiniaturizeNotification, "minimized"),
            (NSWindow.didDeminiaturizeNotification, "restored"),
            (NSWindow.didEnterFullScreenNotification, "entered full screen"),
            (NSWindow.didExitFullScreenNotification, "left full screen"),
            (NSWindow.willCloseNotification, "will close")
        ]
        let name = self.name
        for (notification, label) in events {
            let token = NotificationCenter.default.addObserver(forName: notification, object: window, queue: .main) { _ in
                DebugLog.shared.record(.window, "\(name) window \(label)")
            }
            tokens.append(token)
        }
    }

    private func stopObserving() {
        for token in tokens {
            NotificationCenter.default.removeObserver(token)
        }
        tokens = []
        observed = nil
    }
}

/// The queue window, as opposed to Settings. Dock and Open With drops keep one of these.
public enum QueueWindow {
    public static let marker = NSUserInterfaceItemIdentifier("com.arezhik.MP4SubRip.queue")

    @MainActor
    public static func keepOne() {
        let windows = NSApp.windows
            .filter { $0.identifier == marker && ($0.isVisible || $0.isMiniaturized) }
            .sorted { $0.windowNumber < $1.windowNumber }
        guard let keeper = windows.first else { return }
        for extra in windows.dropFirst() {
            extra.close()
        }
        if keeper.isMiniaturized {
            keeper.deminiaturize(nil)
        }
        keeper.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }
}

/// The queue window publishes this. Settings does not, so its menus stay disabled.
/// Public so `MP4SubRipUI` and the app (and a future host) share `\.queueCommands`.
private struct QueueCommandFocusKey: FocusedValueKey {
    typealias Value = CommandState
}

extension FocusedValues {
    public var queueCommands: CommandState? {
        get { self[QueueCommandFocusKey.self] }
        set { self[QueueCommandFocusKey.self] = newValue }
    }
}
