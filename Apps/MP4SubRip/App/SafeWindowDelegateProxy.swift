import AppKit

// Lives in the standalone app target so this class name cannot clash with
// MKVForge's copy. Use it only when a window must veto a close. A Swift
// NSWindowDelegate otherwise answers `responds(to:)` with YES for every
// optional method; AppKit then sends one that is not implemented and the
// window stops responding. List every method you implement in `implemented`,
// and forward everything else.
//
// Install with `proxy.install(on: window)` from an NSView's viewDidMoveToWindow.
// Keep the proxy alive (store it on that view); NSWindow.delegate is weak.

final class SafeWindowDelegateProxy: NSObject, NSWindowDelegate {
    weak var forward: NSWindowDelegate?
    var allowClose = false
    /// Return false to keep the window open, then call `closeNow(_:)` when ready.
    var shouldClose: (NSWindow) -> Bool = { _ in true }
    var onClose: () -> Void = {}

    func install(on window: NSWindow) {
        if window.delegate !== self {
            forward = window.delegate
            window.delegate = self
        }
    }

    func closeNow(_ window: NSWindow) {
        allowClose = true
        window.close()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if allowClose {
            allowClose = false
            return true
        }
        return shouldClose(sender)
    }

    func windowWillClose(_ notification: Notification) {
        onClose()
        forward?.windowWillClose?(notification)
    }

    /// Selectors this object actually implements. Add to this set whenever you add a
    /// delegate method above. Everything else goes to SwiftUI's own delegate.
    private static let implemented: Set<Selector> = [
        #selector(windowShouldClose(_:)),
        #selector(windowWillClose(_:))
    ]

    override func responds(to aSelector: Selector!) -> Bool {
        guard let aSelector else { return false }
        if Self.implemented.contains(aSelector) { return true }
        return forward?.responds(to: aSelector) ?? false
    }

    override func forwardingTarget(for aSelector: Selector!) -> Any? {
        guard let aSelector, !Self.implemented.contains(aSelector) else { return nil }
        return forward
    }
}
