import Foundation
import Observation

/// Placeholder store for the Subtitles module. Phase 1 keeps a note so tests
/// can show the store survives sidebar changes.
@MainActor
@Observable
public final class SubtitlesModuleStore {
    public var note: String = ""

    public init() {}
}

/// Store for the MKV Tools module. The selected tool survives sidebar changes.
/// Embedded app models stay in the host app target so this package stays Linux-safe.
@MainActor
@Observable
public final class MKVToolsModuleStore {
    public var note: String = ""
    public var selectedSubmode: MKVToolsSubmode = .mkvForge

    public init() {}
}

/// Placeholder store for the Rename module.
@MainActor
@Observable
public final class RenameModuleStore {
    public var note: String = ""

    public init() {}
}

/// Host-owned selection and per-module stores. The app creates one instance
/// and passes it down. Switching `selectedModule` does not replace the stores.
@MainActor
@Observable
public final class HostState {
    public var selectedModule: HostModule = .subtitles
    public let subtitles = SubtitlesModuleStore()
    public let mkvTools = MKVToolsModuleStore()
    public let rename = RenameModuleStore()

    public init() {}
}
