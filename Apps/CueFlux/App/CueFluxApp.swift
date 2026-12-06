import AppKit
import CueFluxCore
import MediaCore
import MediaUI
import SwiftUI

/// One main window and a Settings scene. Closing the window quits.
/// The app does not observe the model, so menus do not rebuild on every scan tick.
@main
struct CueFluxApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Window("CueFlux", id: "main") {
            ContentView()
                .environmentObject(appDelegate.model)
                .defaultAppStorage(UITestingLaunch.defaults)
        }
        .defaultSize(width: 900, height: 600)
        .windowResizability(.contentMinSize)
        .defaultLaunchBehavior(.presented)
        .restorationBehavior(UITestingLaunch.isActive ? .disabled : .automatic)
        .commands {
            AppCommands(model: appDelegate.model, commands: appDelegate.model.commands)
        }

        Settings {
            SettingsView()
                .environmentObject(appDelegate.model)
                .defaultAppStorage(UITestingLaunch.defaults)
        }
        .windowResizability(.contentSize)
    }
}

/// File, View, and Help items. Shortcuts live only here, so none are registered twice.
struct AppCommands: Commands {
    let model: AppModel
    @ObservedObject var commands: CommandState

    private var flags: CommandFlags { commands.flags }

    var body: some Commands {
        let _ = rememberMainWindow()

        CommandGroup(replacing: .newItem) {
            Button("Choose Folder…") {
                model.chooseFolder()
            }
            .keyboardShortcut("o", modifiers: .command)
            .disabled(!flags.canChooseFolder)

            Menu("Open Recent") {
                if flags.recents.isEmpty {
                    Button("No Recent Folders") {}
                        .disabled(true)
                } else {
                    ForEach(flags.recents) { recent in
                        Button(recent.name) {
                            model.openRecent(recent)
                        }
                    }
                    Divider()
                    Button("Clear Menu") {
                        model.clearRecents()
                    }
                }
            }
        }

        CommandGroup(after: .newItem) {
            Button("Scan") {
                model.scan()
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(!flags.canScan)

            Button("Stop") {
                model.stopScan()
            }
            .keyboardShortcut(.cancelAction)
            .disabled(!flags.isScanning)
        }

        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Copy Path") {
                model.copySelectedPaths()
            }
            .keyboardShortcut("c", modifiers: [.command, .option])
            .disabled(!flags.canCopyPath)
        }

        CommandGroup(before: .toolbar) {
            Button("All Files") {
                model.setFilter(.allFiles)
            }
            .keyboardShortcut("1", modifiers: .command)
            .disabled(!flags.canFilter || flags.filter == .allFiles)

            Button("Needs Optimization") {
                model.setFilter(.needsOptimization)
            }
            .keyboardShortcut("2", modifiers: .command)
            .disabled(!flags.canFilter || flags.filter == .needsOptimization)

            Divider()
        }

        CommandGroup(replacing: .help) {
            Button("Export Debug Log…") {
                model.exportDebugLog()
            }
        }
    }

    @Environment(\.openWindow) private var openWindow

    /// Commands exist when no window does. Closing the main window quits, so this
    /// is the UI-test opener. It does not close the window.
    private func rememberMainWindow() {
        let open = openWindow
        UITestingWindowPresenter.rememberOpenMainWindow {
            open(id: "main")
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) lazy var model = AppModel()

    func applicationWillFinishLaunching(_ notification: Notification) {
        UITestingLaunch.prepare()
        UITestingWindowPresenter.prepareForLaunch()
        DebugLog.shared.configure(
            appName: "CueFlux",
            directory: DebugLog.libraryLogsDirectory(appName: "CueFlux"),
            mirror: { AppLog.write($0) }
        )
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        !UITestingLaunch.isActive
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        UITestingWindowPresenter.start(
            mainWindowID: UITestingLaunch.mainWindowID,
            defaultSize: CGSize(width: 900, height: 600),
            openMainWindow: { UITestingWindowPresenter.openRememberedMainWindow() }
        )
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        UITestingWindowPresenter.applicationShouldHandleReopen(hasVisibleWindows: flag)
    }

    /// One window and no documents: closing it quits. Phase 1 never optimizes, so quit is immediate.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        model.shouldTerminate()
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.willTerminate()
        DebugLog.shared.record(.lifecycle, "Quit")
    }
}
