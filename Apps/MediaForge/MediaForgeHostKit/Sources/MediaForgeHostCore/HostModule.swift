import Foundation

/// Sidebar module in the MediaForge host. Phase 1 keeps sub-mode names as
/// data only; the shell does not show them.
public enum HostModule: String, CaseIterable, Identifiable, Hashable, Sendable {
    case subtitles
    case mkvTools
    case rename

    public var id: HostModule { self }

    public var title: String {
        switch self {
        case .subtitles: "Subtitles"
        case .mkvTools: "MKV Tools"
        case .rename: "Rename"
        }
    }

    public var symbolName: String {
        switch self {
        case .subtitles: "captions.bubble"
        case .mkvTools: "film.stack"
        case .rename: "pencil"
        }
    }

    public var shortcutKey: String {
        switch self {
        case .subtitles: "1"
        case .mkvTools: "2"
        case .rename: "3"
        }
    }

    /// Sub-mode titles the shell can show. MKV Tools lists the embedded apps.
    /// MKVTemper is deferred and is not a sub-mode.
    public var submodeTitles: [String] {
        switch self {
        case .subtitles: ["Text", "PGS"]
        case .mkvTools: MKVToolsSubmode.titles
        case .rename: []
        }
    }
}

/// Active MKV Tools tools. MKVTemper is omitted until a later phase.
public enum MKVToolsSubmode: String, CaseIterable, Identifiable, Hashable, Sendable {
    case mkvForge
    case cueFlux

    public var id: MKVToolsSubmode { self }

    public var title: String {
        switch self {
        case .mkvForge: "MKVForge"
        case .cueFlux: "CueFlux"
        }
    }

    public static var titles: [String] {
        allCases.map(\.title)
    }
}

/// Layout numbers from the MKV Tools design contract, with MKVTemper omitted.
public enum MKVToolsChrome {
    public static let toolHeaderHeight: Double = 52
    public static let windowDefaultWidth: Double = 1140
    public static let windowDefaultHeight: Double = 700
    public static let windowMinWidth: Double = 1100
    public static let windowMinHeight: Double = 640
    public static let selectorSegmentWidth: Double = 128
    public static let toolbarIconPointSize: Double = 16
    public static let headerIconPointSize: Double = 22
    public static let toolbarIconCornerRadius: Double = 3.5
    public static let headerIconCornerRadius: Double = 5
    public static let toolbarIconTitleGap: Double = 6
    public static let headerIconTitleGap: Double = 8
    public static let headerTitlePointSize: Double = 15
    public static let mkvForgeToolbarIcon = "MKVForgeSectionIcon16"
    public static let mkvForgeHeaderIcon = "MKVForgeSectionIcon22"
    public static let cueFluxToolbarIcon = "CueFluxSectionIcon16"
    public static let cueFluxHeaderIcon = "CueFluxSectionIcon22"
}

/// The host prompts before quit when either embedded tool has a running job.
public enum HostQuitGuard {
    public static func shouldPromptBeforeQuit(
        mkvForgeJobRunning: Bool,
        cueFluxJobRunning: Bool
    ) -> Bool {
        mkvForgeJobRunning || cueFluxJobRunning
    }
}

/// The host owns ⌘1–⌘3 for the sidebar. Embedded tool menus drop ⌘1 and ⌘2.
public enum HostMenuShortcutPolicy {
    public static let sidebarShortcutKeys = ["1", "2", "3"]

    public static func allowsToolShortcut(_ key: String, embedded: Bool) -> Bool {
        if embedded && (key == "1" || key == "2") {
            return false
        }
        return true
    }
}

/// One toolbar segment: a single icon and a single title, in sub-mode order.
public struct MKVToolsSelectorSegment: Equatable, Sendable {
    public var mode: MKVToolsSubmode
    public var title: String
    public var iconName: String

    public init(mode: MKVToolsSubmode, title: String, iconName: String) {
        self.mode = mode
        self.title = title
        self.iconName = iconName
    }
}

/// Segment content for the MKV Tools toolbar picker.
public enum MKVToolsSelectorSpec {
    public static var segments: [MKVToolsSelectorSegment] {
        MKVToolsSubmode.allCases.map { mode in
            MKVToolsSelectorSegment(
                mode: mode,
                title: mode.title,
                iconName: iconName(for: mode)
            )
        }
    }

    public static func iconName(for mode: MKVToolsSubmode) -> String {
        switch mode {
        case .mkvForge:
            MKVToolsChrome.mkvForgeToolbarIcon
        case .cueFlux:
            MKVToolsChrome.cueFluxToolbarIcon
        }
    }
}
