import AppKit
import MediaCore
import MediaUI
import PGS2SRTUI

/// Receives files opened from the Dock or from Finder's Open With.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Files that arrive before the window exists, plus the handler that takes later ones.
    /// The lock is why this shared state is safe to touch from the Dock callback.
    private final class Inbox: @unchecked Sendable {
        private let lock = NSLock()
        private var deliver: (([URL]) -> Void)?
        private var pending: [URL] = []

        func accept(_ urls: [URL]) {
            lock.lock()
            let deliver = self.deliver
            if deliver == nil {
                pending.append(contentsOf: urls)
            }
            lock.unlock()
            deliver?(urls)
        }

        func setDeliver(_ deliver: @escaping ([URL]) -> Void) -> [URL] {
            lock.lock()
            self.deliver = deliver
            let urls = pending
            pending = []
            lock.unlock()
            return urls
        }
    }

    private static let inbox = Inbox()

    func applicationWillFinishLaunching(_ notification: Notification) {
        UITestingWindowPresenter.prepareForLaunch()
    }

    /// Reports secure-coding support only. It does not turn window restoration on or off.
    /// Under `--uitesting` the queue scene uses `restorationBehavior(.disabled)`.
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        !UITestingLaunch.isActive
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        UITestingWindowPresenter.start(
            mainWindowID: UITestingLaunch.mainWindowID,
            defaultSize: CGSize(width: 720, height: 560),
            openMainWindow: { UITestingWindowPresenter.openRememberedMainWindow() }
        )
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        UITestingWindowPresenter.applicationShouldHandleReopen(hasVisibleWindows: flag)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model = AppModel.shared, model.hasReviewsNeedingSave() else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Do you want to save the subtitles that are not saved yet?"
        alert.informativeText = "Save writes each .srt file. Don't Save leaves them unsaved."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Don't Save")
        alert.addButton(withTitle: "Cancel")
        if alert.buttons.count > 2 {
            alert.buttons[2].keyEquivalent = "\u{1b}"
        }
        switch alert.runModal() {
        case .alertSecondButtonReturn:
            model.discardAllUnsavedEdits()
            return .terminateNow
        case .alertFirstButtonReturn:
            Task { @MainActor in
                await model.saveAllReviewed()
                NSApp.reply(toApplicationShouldTerminate: !model.hasReviewsNeedingSave())
            }
            return .terminateLater
        default:
            return .terminateCancel
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        DebugLog.shared.record(.lifecycle, "Quit")
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        AppDelegate.inbox.accept(urls)
        // The open event can also create a window. Drop the extra one after
        // SwiftUI has had a turn to show it, and again once its view exists.
        Task { @MainActor in
            QueueWindow.keepOne()
            await Task.yield()
            QueueWindow.keepOne()
        }
    }

    /// Installs the handler and returns files that arrived before the window existed.
    static func setDeliver(_ deliver: @escaping ([URL]) -> Void) -> [URL] {
        inbox.setDeliver(deliver)
    }
}
