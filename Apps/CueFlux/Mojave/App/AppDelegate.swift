import AppKit
import CueFluxMojaveCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow?
    /// Keeps CueFluxMojaveCore linked. Stage #104 builds the real window.
    private let coreSymbol = MkcleanVersionBanner.self

    func applicationDidFinishLaunching(_ notification: Notification) {
        _ = coreSymbol
        NSWindow.allowsAutomaticWindowTabbing = false
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 960, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "CueFlux"
        window.minSize = NSSize(width: 760, height: 480)
        window.center()
        window.makeKeyAndOrderFront(nil)
        self.window = window
    }
}
