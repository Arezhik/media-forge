import Foundation

// Menu bar, shortcuts, and the row context menu for issue #28.
// The app paints these and routes them through the focused queue window.
// Enablement reads `CommandFlags` only, so a progress tick cannot rebuild a menu.

/// One queue command. Settings is not here: it is the system Settings item (⌘,)
/// opened with `SettingsLink`.
public enum MenuCommand: String, Equatable, Sendable, CaseIterable, Hashable {
    case addFiles
    case chooseOutput
    case extract
    case stop
    case cancelAll
    case clearProcessed
    case clearAllFinished
    case selectAll
    case remove
    case retry
    case revealOutput
    case showVideo
    case openSubtitle
    case showError
    case quickLook
}

public enum MenuBarSection: String, Equatable, Sendable, CaseIterable, Hashable {
    case file
    case edit
    case queue
}

/// A fixed shortcut. Phase 2 chords stay the first shortcut of their command.
public struct MenuShortcut: Equatable, Sendable, Hashable {
    public var key: String
    public var command: Bool
    public var shift: Bool
    public var option: Bool

    public init(key: String, command: Bool = false, shift: Bool = false, option: Bool = false) {
        self.key = key
        self.command = command
        self.shift = shift
        self.option = option
    }
}

/// What a menu needs in order to enable a command. No progress, no row text.
public struct MenuContext: Equatable, Sendable {
    public var hasFocusedQueue: Bool
    public var textFieldFocused: Bool
    public var hasRows: Bool
    public var flags: CommandFlags

    public init(
        hasFocusedQueue: Bool,
        textFieldFocused: Bool,
        hasRows: Bool,
        flags: CommandFlags
    ) {
        self.hasFocusedQueue = hasFocusedQueue
        self.textFieldFocused = textFieldFocused
        self.hasRows = hasRows
        self.flags = flags
    }
}

public enum MenuCommandCatalog {
    /// Toolbar controls that must also appear in the menu bar. Settings is separate.
    public static let toolbarCommands: [MenuCommand] = [
        .addFiles, .clearProcessed, .clearAllFinished, .cancelAll, .extract, .stop
    ]

    /// The toolbar uses this control. The app menu's Settings item keeps ⌘,.
    public static let settingsControl = "SettingsLink"
    public static let settingsShortcut = MenuShortcut(key: ",", command: true)

    /// Context menu order from the spec. Hidden when the action does not apply.
    public static let contextOrder: [MenuCommand] = [
        .revealOutput, .showVideo, .openSubtitle, .retry, .showError, .remove
    ]

    public static func isSettings(_ shortcut: MenuShortcut) -> Bool {
        shortcut == settingsShortcut
    }

    public static func shortcuts(for command: MenuCommand) -> [MenuShortcut] {
        switch command {
        case .addFiles:
            return [MenuShortcut(key: "o", command: true)]
        case .chooseOutput:
            return [MenuShortcut(key: "o", command: true, shift: true)]
        case .extract:
            // ⌘↩ is the Phase 2 shortcut. ⌘R is the same command.
            return [
                MenuShortcut(key: "return", command: true),
                MenuShortcut(key: "r", command: true)
            ]
        case .stop:
            return [MenuShortcut(key: ".", command: true)]
        case .cancelAll:
            return []
        case .clearProcessed:
            return [MenuShortcut(key: "k", command: true, shift: true)]
        case .clearAllFinished:
            return [MenuShortcut(key: "delete", command: true, option: true)]
        case .selectAll:
            return [MenuShortcut(key: "a", command: true)]
        case .remove:
            return [MenuShortcut(key: "delete")]
        case .retry, .showVideo, .openSubtitle, .showError:
            return []
        case .revealOutput:
            return [MenuShortcut(key: "r", command: true, shift: true)]
        case .quickLook:
            return [MenuShortcut(key: " ")]
        }
    }

    /// The shortcut drawn on the menu item. Remove's ⌫ lives on Edit, not also on Queue.
    /// Extract keeps ⌘↩ visible; ⌘R is the alternate and is not a second menu item.
    public static func visibleShortcut(for command: MenuCommand, in section: MenuBarSection) -> MenuShortcut? {
        if command == .remove && section != .edit { return nil }
        return shortcuts(for: command).first
    }

    public static func command(matching shortcut: MenuShortcut) -> MenuCommand? {
        for command in MenuCommand.allCases {
            if shortcuts(for: command).contains(shortcut) { return command }
        }
        return nil
    }

    public static func commands(in section: MenuBarSection, isRunning: Bool) -> [MenuCommand] {
        switch section {
        case .file:
            var items: [MenuCommand] = [.addFiles, .chooseOutput]
            items.append(isRunning ? .stop : .extract)
            items.append(contentsOf: [.cancelAll, .clearProcessed, .clearAllFinished, .quickLook])
            return items
        case .edit:
            return [.selectAll, .remove]
        case .queue:
            return [.retry, .revealOutput, .showVideo, .openSubtitle, .showError, .remove]
        }
    }

    public static func title(_ command: MenuCommand, section: MenuBarSection) -> String {
        switch command {
        case .addFiles:
            return "Add Files"
        case .chooseOutput:
            return "Choose Output Folder…"
        case .extract:
            return "Extract Subtitles"
        case .stop:
            return "Stop"
        case .cancelAll:
            return "Cancel All"
        case .clearProcessed:
            return "Clear Processed"
        case .clearAllFinished:
            return "Clear All Finished"
        case .selectAll:
            return "Select All"
        case .remove:
            return section == .edit ? "Remove" : "Remove from Queue"
        case .retry:
            return "Retry"
        case .revealOutput:
            return "Reveal in Finder"
        case .showVideo:
            return "Show Video in Finder"
        case .openSubtitle:
            return "Open Subtitle"
        case .showError:
            return "Show Error…"
        case .quickLook:
            return "Quick Look"
        }
    }

    public static func contextTitle(_ command: MenuCommand) -> String {
        switch command {
        case .revealOutput:
            return "Reveal Output"
        case .showVideo:
            return "Show Video"
        case .openSubtitle:
            return "Open Subtitle"
        case .retry:
            return "Retry"
        case .showError:
            return "Show Error…"
        case .remove:
            return "Remove"
        default:
            return title(command, section: .queue)
        }
    }

    public static func contextCommands(_ actions: RowActionSet) -> [MenuCommand] {
        contextOrder.filter { applies($0, actions) }
    }

    /// Delete, Select All, and Space keep editing when a text field is focused.
    public static func performsQueueAction(_ command: MenuCommand, textFieldFocused: Bool) -> Bool {
        guard textFieldFocused else { return true }
        switch command {
        case .remove, .selectAll, .quickLook:
            return false
        default:
            return true
        }
    }

    public static func isEnabled(_ command: MenuCommand, in context: MenuContext) -> Bool {
        guard context.hasFocusedQueue else { return false }
        switch command {
        case .addFiles:
            return true
        case .chooseOutput:
            return !context.flags.isRunning
        case .extract:
            return context.flags.canExtract
        case .stop, .cancelAll:
            return context.flags.isRunning
        case .clearProcessed:
            return context.flags.canClearProcessed
        case .clearAllFinished:
            return context.flags.canClearAllFinished
        case .selectAll:
            return context.hasRows && !context.textFieldFocused
        case .remove:
            return context.flags.canRemoveSelection && !context.textFieldFocused
        case .retry:
            return context.flags.canRetry
        case .revealOutput:
            return context.flags.canReveal
        case .showVideo:
            return context.flags.canShowVideo
        case .openSubtitle:
            return context.flags.canOpenSubtitle
        case .showError:
            return context.flags.canShowError
        case .quickLook:
            return context.flags.canShowVideo && !context.textFieldFocused
        }
    }

    private static func applies(_ command: MenuCommand, _ actions: RowActionSet) -> Bool {
        switch command {
        case .revealOutput:
            return actions.reveal
        case .showVideo:
            return actions.showVideo
        case .openSubtitle:
            return actions.openSubtitle
        case .retry:
            return actions.retry
        case .showError:
            return actions.showError
        case .remove:
            return actions.remove
        default:
            return false
        }
    }
}
