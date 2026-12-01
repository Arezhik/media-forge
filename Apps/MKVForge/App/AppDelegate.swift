import AppKit
import MediaCore
import MediaUI
import MKVForgeCore

/// App lifecycle hooks. MKVForge takes no files from the Dock or Finder's Open With,
/// so there is no `application(_:open:)` handler and no document types in Info.plist.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Created on first use, from the App's body at launch.
    private(set) lazy var model = AppModel(defaults: UITestingLaunch.defaults)

    func applicationWillFinishLaunching(_ notification: Notification) {
        UITestingWindowPresenter.prepareForLaunch()
    }

    /// Reports secure-coding support only. It does not turn window restoration on or off.
    /// Under `--uitesting` the main scene uses `restorationBehavior(.disabled)`.
    /// Closing the main window still quits. The presenter never closes it.
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        !UITestingLaunch.isActive
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        UITestingWindowPresenter.start(
            mainWindowID: UITestingLaunch.mainWindowID,
            defaultSize: CGSize(width: 980, height: 640),
            openMainWindow: { UITestingWindowPresenter.openRememberedMainWindow() }
        )
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        UITestingWindowPresenter.applicationShouldHandleReopen(hasVisibleWindows: flag)
    }

    /// ⌘Q, the Dock's Quit, logout and shutdown: G1 while a batch runs (v2.1 §1.4).
    /// Never holds `.terminateLater` across a file.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        model.shouldTerminate()
    }

    /// One window and no documents: closing it quits (v2.1 §1.6).
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    /// Auto-detect runs again when the app becomes active (v2 §9).
    func applicationDidBecomeActive(_ notification: Notification) {
        model.detectTool()
        model.refreshNotificationStatus()
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.willTerminate()
        DebugLog.shared.record(.lifecycle, "Quit")
    }
}
