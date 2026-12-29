import AppKit
import CueFluxCore
import CueFluxUI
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
                .background { MainWindowGate(model: appDelegate.model) }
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
                model.stopCurrent()
            }
            .keyboardShortcut(.cancelAction)
            .disabled(stopDisabled)

            Button("Optimize Selected…") {
                model.presentOptimizeSheet()
            }
            .keyboardShortcut("o", modifiers: [.command, .shift])
            .disabled(!flags.canOptimize)

            Divider()
            Button("Export CSV…") {
                model.exportCSV()
            }
            .keyboardShortcut("e", modifiers: [.command, .shift])
            .disabled(!flags.canExportCSV)
            .accessibilityIdentifier("cueflux.menu.exportCSV")
        }

        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Select All Optimizable") {
                model.selectAllOptimizable()
            }
            .disabled(!flags.canSelectAllOptimizable)
            .accessibilityIdentifier("cueflux.menu.selectAllOptimizable")
            Button("Deselect All") {
                model.deselectAll()
            }
            .disabled(!flags.canDeselectAll)
            .accessibilityIdentifier("cueflux.menu.deselectAll")
            Divider()
            Button("Copy Path") {
                model.copySelectedPaths()
            }
            .keyboardShortcut("c", modifiers: [.command, .option])
            .disabled(!flags.canCopyPath)
        }

        CommandGroup(before: .toolbar) {
            Toggle("Optimizable Only", isOn: Binding(
                get: { flags.optimizableOnly },
                set: { model.setOptimizableOnly($0) }
            ))
            .keyboardShortcut("2", modifiers: .command)
            .disabled(!flags.canFilter)

            Divider()
        }

        CommandGroup(replacing: .help) {
            Button("Export Debug Log…") {
                model.exportDebugLog()
            }
            .accessibilityIdentifier("cueflux.menu.exportDebugLog")
            Divider()
            Button("Third-Party Licenses") {
                model.showLicenses()
            }
            .accessibilityIdentifier("cueflux.menu.thirdPartyLicenses")
            #if DEBUG
            Divider()
            Button("Simulate Exception Crash") {
                DispatchQueue.main.async {
                    NSException(name: .genericException, reason: "Simulated exception (Debug menu)", userInfo: nil).raise()
                }
            }
            .accessibilityIdentifier("cueflux.menu.help.simulateExceptionCrash")
            Button("Simulate Signal Crash") {
                raise(SIGSEGV)
            }
            .accessibilityIdentifier("cueflux.menu.help.simulateSignalCrash")
            Divider()
            Button("Simulate Hang") {
                Thread.sleep(forTimeInterval: 25)
            }
            .accessibilityIdentifier("cueflux.menu.help.simulateHang")
            #endif
        }
    }

    private var stopDisabled: Bool {
        if flags.quitAlertVisible || flags.isStopping { return true }
        return !flags.isScanning && !flags.isOptimizing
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
        RelaunchPrompts.make = { diagnosis, window, debugLog, onResolved in
            RelaunchPromptController(
                diagnosis: diagnosis,
                window: window,
                debugLog: debugLog,
                onResolved: onResolved
            )
        }
        UITestingLaunch.prepare()
        UITestingWindowPresenter.prepareForLaunch()
        DebugLog.shared.configure(
            appName: "CueFlux",
            directory: DebugLog.libraryLogsDirectory(appName: "CueFlux"),
            homeDirectory: RealHome.path(),
            mirror: { AppLog.write($0) }
        )
        DiagnosticsCapture.shared.start()
        DiagnosticsCapture.shared.currentState = { [weak self] in self?.model.diagnosticsState ?? "idle" }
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

    /// One window and no documents: closing it quits. While optimizing, the window stays up for the alert.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        model.shouldTerminate()
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.willTerminate()
        DebugLog.shared.record(.lifecycle, "Quit")
        DiagnosticsCapture.shared.end()
    }
}

/// Keeps SwiftUI's window delegate and asks the model before a close while optimizing.
struct MainWindowGate: NSViewRepresentable {
    var model: AppModel

    func makeNSView(context: Context) -> MainWindowGateView {
        let view = MainWindowGateView()
        view.model = model
        return view
    }

    func updateNSView(_ view: MainWindowGateView, context: Context) {
        view.model = model
        view.installIfNeeded()
    }
}

final class MainWindowGateView: NSView {
    var model: AppModel?
    private let proxy = SafeWindowDelegateProxy()

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        installIfNeeded()
    }

    func installIfNeeded() {
        guard let window, let model else { return }
        model.attachMainWindow(window)
        proxy.model = model
        proxy.install(on: window)
    }
}

/// Forwards every delegate call except close. NSWindow.delegate is weak, so the view owns this.
final class SafeWindowDelegateProxy: NSObject, NSWindowDelegate {
    weak var forward: NSWindowDelegate?
    var allowClose = false
    weak var model: AppModel?

    func install(on window: NSWindow) {
        if window.delegate !== self {
            forward = window.delegate
            window.delegate = self
        }
    }

    /// Close decisions touch main-actor model state. The method itself is main-actor isolated.
    @MainActor
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if allowClose {
            allowClose = false
            return true
        }
        return model?.mainWindowShouldClose() ?? true
    }

    /// Close cleanup touches main-actor model state. The method itself is main-actor isolated.
    @MainActor
    func windowWillClose(_ notification: Notification) {
        model?.mainWindowWillClose()
        forward?.windowWillClose?(notification)
    }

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
