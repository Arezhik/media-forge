import AppKit
import MediaUI
import SwiftUI

@main
struct RecastApp: App {
    @NSApplicationDelegateAdaptor(RecastDelegate.self) private var appDelegate
    @State private var model = AppModel()

    var body: some Scene {
        Window("Recast", id: "recast.main") {
            ContentView(model: model)
                .frame(minWidth: 720, minHeight: 460)
                .defaultAppStorage(UITestingLaunch.defaults)
        }
        .defaultSize(width: 960, height: 600)
        .windowResizability(.contentMinSize)
        .defaultLaunchBehavior(.presented)
        .restorationBehavior(UITestingLaunch.isActive ? .disabled : .automatic)
        .commands {
            RecastCommands(model: model)
        }
    }
}

@MainActor
final class RecastDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        UITestingWindowPresenter.prepareForLaunch()
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        !UITestingLaunch.isActive
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        UITestingWindowPresenter.start(
            mainWindowID: UITestingLaunch.mainWindowID,
            defaultSize: CGSize(width: 960, height: 600),
            openMainWindow: { UITestingWindowPresenter.openRememberedMainWindow() }
        )
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        UITestingWindowPresenter.applicationShouldHandleReopen(hasVisibleWindows: flag)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

struct RecastCommands: Commands {
    var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        let _ = rememberMainWindow()

        CommandGroup(replacing: .newItem) {
            Button("Choose Source Folder…") {
                model.chooseSource()
            }
            .keyboardShortcut("o", modifiers: .command)
            .disabled(model.isRenaming)
            .accessibilityIdentifier("recast.menu.chooseSource")

            Button("Choose Target Folder…") {
                model.chooseTarget()
            }
            .keyboardShortcut("o", modifiers: [.command, .shift])
            .disabled(model.isRenaming)
            .accessibilityIdentifier("recast.menu.chooseTarget")
        }

        CommandGroup(after: .newItem) {
            Button("Rescan") {
                model.rescan()
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(!model.canRescan)
            .accessibilityIdentifier("recast.menu.rescan")

            Button("Rename…") {
                model.requestRename()
            }
            .disabled(!model.canRename)
            .accessibilityIdentifier("recast.menu.rename")
        }

        CommandGroup(replacing: .undoRedo) {
            Button("Undo Rename") {
                model.undo()
            }
            .keyboardShortcut("z", modifiers: .command)
            .disabled(!model.canUndoRename)
            .accessibilityIdentifier("recast.menu.undoRename")

            Button("Redo Rename") {
                model.redo()
            }
            .keyboardShortcut("z", modifiers: [.command, .shift])
            .disabled(!model.canRedoRename)
            .accessibilityIdentifier("recast.menu.redoRename")
        }
    }

    private func rememberMainWindow() {
        let open = openWindow
        UITestingWindowPresenter.rememberOpenMainWindow {
            open(id: "recast.main")
        }
    }
}
