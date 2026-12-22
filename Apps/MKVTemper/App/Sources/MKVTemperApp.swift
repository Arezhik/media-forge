import AppKit
import MediaCore
import MediaUI
import SwiftUI

@main
struct MKVTemperApp: App {
    @NSApplicationDelegateAdaptor(MKVTemperDelegate.self) private var appDelegate
    @StateObject private var model = ScanModel()

    var body: some Scene {
        Window("MKVTemper", id: "main") {
            ContentView(model: model)
                .frame(minWidth: 860, minHeight: 520)
        }
        .defaultSize(width: 1140, height: 700)
        .windowResizability(.contentMinSize)
        .windowToolbarStyle(.unified)
        .defaultLaunchBehavior(.presented)
        .restorationBehavior(UITestLaunch.isActive ? .disabled : .automatic)
        .commands {
            MKVTemperCommands(model: model)
        }
    }
}

@MainActor
final class MKVTemperDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        UITestingWindowPresenter.prepareForLaunch()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        UITestingWindowPresenter.start(
            mainWindowID: ContentView.windowID,
            defaultSize: CGSize(width: 1140, height: 700),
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

struct MKVTemperCommands: Commands {
    @ObservedObject var model: ScanModel
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        let _ = rememberMainWindow()

        CommandMenu("Mode") {
            Button("Scan Mode") { model.mode = .scan }
                .keyboardShortcut("1", modifiers: .command)
            Button("Fix Mode") { model.mode = .fix }
                .keyboardShortcut("2", modifiers: .command)
            Divider()
            Button("Run Scan / Fix") {
                if model.mode == .scan {
                    model.scanQueued()
                } else {
                    model.startFixSelected()
                }
            }
            .keyboardShortcut("r", modifiers: .command)
            Button("Stop") {
                if model.mode == .scan {
                    model.cancelScan()
                } else {
                    model.stopFix()
                }
            }
            .keyboardShortcut(".", modifiers: .command)
        }
    }

    private func rememberMainWindow() {
        let open = openWindow
        UITestingWindowPresenter.rememberOpenMainWindow {
            open(id: "main")
        }
    }
}
