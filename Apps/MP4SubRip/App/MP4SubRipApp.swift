import MediaUI
import MP4SubRipCore
import SwiftUI

// Structure copied from PGS2SRT (App/PGS2SRTApp.swift): one queue WindowGroup that
// claims Dock and Open With events, a Settings scene, and Help > Export Debug Log.
@main
struct MP4SubRipApp: App {
    // @State, not @StateObject (a change from PGS2SRT, not yet tried on a Mac): an
    // App that observes the model re-runs this body, and its menus, on every queue
    // change. That is the likely cause of PGS2SRT #35 (menus flicker while
    // converting). Views still observe the model through .environmentObject.
    @State private var model = AppModel()
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup(id: "queue") {
            ContentView()
                .environmentObject(model)
                .defaultAppStorage(UITestingLaunch.defaults)
                // An open queue window takes the file, instead of a new window (PGS2SRT #10).
                .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
        }
        // When no window is open, this scene may create one for a Dock or Open With drop.
        .handlesExternalEvents(matching: ["*"])
        .defaultSize(width: 900, height: 600)
        .defaultLaunchBehavior(.presented)
        .restorationBehavior(UITestingLaunch.isActive ? .disabled : .automatic)
        .commands {
            AppCommands(model: model, state: model.commands)
        }

        Settings {
            SettingsView()
                .environmentObject(model)
                .defaultAppStorage(UITestingLaunch.defaults)
                .background {
                    UITestOpenWindowCapture(sceneID: "queue")
                }
        }
    }
}

/// The queue window publishes this. Settings does not, so its menus stay disabled.
private struct QueueCommandFocusKey: FocusedValueKey {
    typealias Value = CommandState
}

extension FocusedValues {
    var queueCommands: CommandState? {
        get { self[QueueCommandFocusKey.self] }
        set { self[QueueCommandFocusKey.self] = newValue }
    }
}

extension MenuShortcut {
    var eventModifiers: EventModifiers {
        var modifiers: EventModifiers = []
        if command { modifiers.insert(.command) }
        if shift { modifiers.insert(.shift) }
        if option { modifiers.insert(.option) }
        return modifiers
    }

    var keyEquivalent: KeyEquivalent {
        switch key {
        case "return":
            return .return
        case "delete":
            return .delete
        case " ":
            return .space
        default:
            return KeyEquivalent(Character(key))
        }
    }
}

/// Menu bar items. They read only `CommandState`, which changes rarely, never the
/// queue rows or `runPresentation`. Progress, the ETA, and the Dock badge stay
/// on `AppModel`, so an open menu does not rebuild during a run (PGS2SRT #35).
/// Actions run on the focused queue window (`FocusedValueKey`), not `AppModel.shared`.
/// Every toolbar button must also be here (PGS2SRT #7, #28).
struct AppCommands: Commands {
    /// Help → Export Debug Log. Queue actions do not use this.
    let model: AppModel
    @ObservedObject var state: CommandState
    @Environment(\.openWindow) private var openWindow
    @FocusedValue(\.queueCommands) private var focused: CommandState?

    private var menuContext: MenuContext {
        MenuContext(
            hasFocusedQueue: focused != nil,
            textFieldFocused: state.textFieldFocused,
            hasRows: state.hasRows,
            flags: state.flags
        )
    }

    var body: some Commands {
        let _ = rememberMainWindow()
        CommandGroup(after: .newItem) {
            ForEach(MenuCommandCatalog.commands(in: .file, isRunning: state.flags.isRunning), id: \.self) { command in
                menuButton(command, section: .file)
            }
        }

        CommandGroup(after: .pasteboard) {
            ForEach(MenuCommandCatalog.commands(in: .edit, isRunning: false), id: \.self) { command in
                menuButton(command, section: .edit)
            }
        }

        CommandMenu("Queue") {
            ForEach(MenuCommandCatalog.commands(in: .queue, isRunning: false), id: \.self) { command in
                if command == .remove {
                    Divider()
                }
                menuButton(command, section: .queue)
            }
        }

        CommandGroup(replacing: .help) {
            Button("Export Debug Log…") {
                model.exportDebugLog()
            }
        }
    }

    /// `Commands` exists when no window does, so Dock reopen and the UI-test presenter can call `openWindow`.
    private func rememberMainWindow() {
        let open = openWindow
        UITestingWindowPresenter.rememberOpenMainWindow {
            open(id: "queue")
        }
    }

    @ViewBuilder
    private func menuButton(_ command: MenuCommand, section: MenuBarSection) -> some View {
        let context = menuContext
        let shortcut = MenuCommandCatalog.visibleShortcut(for: command, in: section)
        if let shortcut {
            Button(MenuCommandCatalog.title(command, section: section)) {
                focused?.perform(command)
            }
            .keyboardShortcut(shortcut.keyEquivalent, modifiers: shortcut.eventModifiers)
            .disabled(!MenuCommandCatalog.isEnabled(command, in: context))
            .accessibilityIdentifier("menu.\(section.rawValue).\(command.rawValue)")
        } else {
            Button(MenuCommandCatalog.title(command, section: section)) {
                focused?.perform(command)
            }
            .disabled(!MenuCommandCatalog.isEnabled(command, in: context))
            .accessibilityIdentifier("menu.\(section.rawValue).\(command.rawValue)")
        }
    }
}
