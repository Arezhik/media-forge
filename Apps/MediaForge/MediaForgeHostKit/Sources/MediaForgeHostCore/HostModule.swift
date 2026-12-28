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

    /// Names only. Phase 1 has no sub-mode UI.
    public var submodeTitles: [String] {
        switch self {
        case .subtitles: ["Text", "PGS"]
        case .mkvTools: ["Split/Remux", "Cue Scan", "Validate & Repair"]
        case .rename: []
        }
    }
}
