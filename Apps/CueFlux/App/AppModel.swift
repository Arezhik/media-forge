import AppKit
import CueFluxCore
import Foundation
import MediaCore
import MediaUI

/// Menu enablement. Menus observe this, not the whole scan, so a streaming row does not rebuild them
/// more than once per update.
struct CommandFlags: Equatable {
    var canChooseFolder = true
    var canScan = false
    var isScanning = false
    var canFilter = false
    var canCopyPath = false
    var filter: ScanListFilter = .allFiles
    var recents: [RecentFolder] = []
}

@MainActor
final class CommandState: ObservableObject {
    @Published var flags = CommandFlags()
}

/// Scan state for the one main window. Phase 1 lists files and flags Cues. It does not optimize.
@MainActor
final class AppModel: ObservableObject {
    let commands = CommandState()

    @Published private(set) var folder: URL?
    @Published private(set) var folderAvailable = false
    @Published private(set) var rows: [ScanRow] = []
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var banner: String?
    @Published private(set) var currentFolder = ""
    @Published var filter: ScanListFilter = .allFiles
    @Published var sortOrder: [KeyPathComparator<ScanRow>]
    @Published var selectedIDs: Set<ScanRow.ID> = []
    @Published private(set) var scanChildFolders: Bool
    @Published private(set) var recents: [RecentFolder] = []

    private let defaults: UserDefaults
    private let scanner: FolderScanner
    private var scanTask: Task<Void, Never>?
    private var scopedFolder: URL?

    enum Phase: Equatable {
        case idle
        case ready
        case unavailable
        case counting
        case scanning(checked: Int, total: Int)
        case stopped(checked: Int, total: Int)
        case results
    }

    init(defaults: UserDefaults = UITestingLaunch.defaults, scanner: FolderScanner = FolderScanner()) {
        self.defaults = defaults
        self.scanner = scanner
        let storedChild = defaults.object(forKey: Keys.scanChildFolders) as? Bool
        scanChildFolders = storedChild ?? true
        sortOrder = [ScanRow.comparator(column: Self.storedColumn(defaults), ascending: Self.storedAscending(defaults))]
        recents = RecentFolderStore.load(from: defaults)
        publish()
        if let input = UITestingLaunch.inputDirectory() {
            adopt(input, bookmark: nil, recordRecent: false)
        }
        logLaunch()
    }

    var isScanning: Bool {
        switch phase {
        case .counting, .scanning:
            return true
        case .idle, .ready, .unavailable, .stopped, .results:
            return false
        }
    }

    var windowTitle: String {
        folder?.lastPathComponent.isEmpty == false ? folder!.lastPathComponent : "CueFlux"
    }

    var windowSubtitle: String {
        guard let folder else { return "" }
        return Self.tildePath(folder.path)
    }

    var filterEnabled: Bool { !rows.isEmpty }

    var flaggedCount: Int { ScanList.flaggedCount(rows.map(\.file)) }

    var visibleRows: [ScanRow] {
        let files = rows.map(\.file)
        let filtered = ScanList.filtered(files, filter: filter)
        let (column, ascending) = ScanRow.column(in: sortOrder) ?? (.name, true)
        return ScanList.sorted(filtered, column: column, ascending: ascending).map { ScanRow(file: $0) }
    }

    var showsTable: Bool {
        switch phase {
        case .counting, .scanning, .stopped, .results:
            return true
        case .idle, .ready, .unavailable:
            return false
        }
    }

    var progressIndeterminate: Bool {
        if case .counting = phase { return true }
        return false
    }

    var progressFraction: Double? {
        if case let .scanning(checked, total) = phase, total > 0 {
            return Double(checked) / Double(total)
        }
        return nil
    }

    var showsProgress: Bool { progressIndeterminate || progressFraction != nil }

    var footerSummary: String {
        switch phase {
        case .idle:
            return ""
        case .ready, .unavailable:
            return "Scan child folders: \(scanChildFolders ? "On" : "Off")"
        case .counting:
            return ScanProgressText.counting
        case let .scanning(checked, total):
            let percent = total > 0 ? Int((Double(checked) / Double(total) * 100).rounded()) : 0
            let place = currentFolder.isEmpty ? "" : " · \(currentFolder)"
            return "\(ScanProgressText.checking(checked, of: total)) files\(place) · \(percent)%"
        case let .stopped(checked, total):
            return "Stopped · \(checked) of \(total) checked"
        case .results:
            return resultsSummary
        }
    }

    var readyTitle: String {
        let name = folder?.lastPathComponent ?? ""
        if folderAvailable {
            return "Ready to Scan “\(name)”"
        }
        return "“\(name)” isn't available. Connect the share or choose another folder."
    }

    var readyDetail: String {
        if !folderAvailable {
            return "Choose another folder to scan."
        }
        if scanChildFolders {
            return "CueFlux will check .mkv files in this folder and in folders inside it. Hidden folders, packages, and folders named Originals are skipped."
        }
        return "CueFlux will check .mkv files in this folder only. Hidden folders, packages, and folders named Originals are skipped."
    }

    func setFilter(_ next: ScanListFilter) {
        guard filterEnabled, filter != next else { return }
        filter = next
        publish()
    }

    func setScanChildFolders(_ on: Bool) {
        guard !isScanning, on != scanChildFolders else { return }
        scanChildFolders = on
        defaults.set(on, forKey: Keys.scanChildFolders)
        DebugLog.shared.record(.lifecycle, "Scan child folders \(on ? "on" : "off")")
        publish()
    }

    func persistSort(_ order: [KeyPathComparator<ScanRow>]) {
        guard let (column, ascending) = ScanRow.column(in: order) else { return }
        defaults.set(column.rawValue, forKey: Keys.sortColumn)
        defaults.set(ascending, forKey: Keys.sortAscending)
    }

    func setSelection(_ ids: Set<ScanRow.ID>) {
        selectedIDs = ids
        publish()
    }

    func chooseFolder() {
        guard !isScanning else { return }
        let start = folder
        FilePanels.chooseFolder(
            title: "Choose Folder",
            message: "CueFlux scans .mkv files in this folder.",
            prompt: "Choose",
            directoryURL: start,
            attachedTo: NSApp.keyWindow
        ) { [weak self] url in
            guard let self, let url else { return }
            let bookmark = Self.bookmarkData(for: url)
            self.adopt(url, bookmark: bookmark, recordRecent: true)
            DebugLog.shared.record(.lifecycle, "Chose a folder")
        }
    }

    func openRecent(_ recent: RecentFolder) {
        guard !isScanning else { return }
        if let data = recent.bookmark {
            var stale = false
            if let url = try? URL(
                resolvingBookmarkData: data,
                options: [.withSecurityScope],
                relativeTo: nil,
                bookmarkDataIsStale: &stale
            ) {
                let bookmark = stale ? Self.bookmarkData(for: url) : data
                adopt(url, bookmark: bookmark, recordRecent: true)
                return
            }
        }
        adopt(URL(fileURLWithPath: recent.path), bookmark: recent.bookmark, recordRecent: true)
    }

    func clearRecents() {
        recents = []
        RecentFolderStore.save([], to: defaults)
        publish()
    }

    func scan() {
        guard let folder, folderAvailable, !isScanning else { return }
        banner = nil
        rows = []
        selectedIDs = []
        currentFolder = folder.lastPathComponent
        phase = .counting
        publish()
        let child = scanChildFolders
        let scanner = self.scanner
        DebugLog.shared.record(.lifecycle, "Scan started")
        scanTask = Task { @MainActor [weak self] in
            guard let self else { return }
            var checked = 0
            var total = 0
            do {
                for try await event in scanner.scan(folder: folder, scanChildFolders: child) {
                    switch event {
                    case .counting:
                        self.phase = .counting
                    case let .progress(now, of):
                        checked = now
                        total = of
                        if of == 0 {
                            self.phase = .results
                        } else {
                            self.phase = .scanning(checked: now, total: of)
                        }
                    case let .file(file):
                        self.rows.append(ScanRow(file: file))
                        self.currentFolder = file.relativeFolder
                    }
                    self.publish()
                }
                if self.phase != .results {
                    self.phase = .results
                }
                DebugLog.shared.record(
                    .lifecycle,
                    "Scan finished: \(self.rows.count) files, \(self.flaggedCount) flagged"
                )
            } catch is CancellationError {
                self.phase = .stopped(checked: checked, total: max(total, checked))
                DebugLog.shared.record(.lifecycle, "Scan stopped")
            } catch {
                self.phase = .stopped(checked: checked, total: max(total, checked))
                self.banner = self.banner(for: error, checked: checked, total: total)
                DebugLog.shared.record(.error, "Scan stopped", isError: true)
            }
            self.scanTask = nil
            self.publish()
        }
    }

    func stopScan() {
        guard isScanning else { return }
        scanTask?.cancel()
    }

    func shouldTerminate() -> NSApplication.TerminateReply {
        scanTask?.cancel()
        return .terminateNow
    }

    func willTerminate() {
        scanTask?.cancel()
        releaseScope()
    }

    func copySelectedPaths() {
        let paths = rows.filter { selectedIDs.contains($0.id) }.map(\.file.url.path)
        guard !paths.isEmpty else { return }
        copyPath(paths.joined(separator: "\n"))
    }

    /// Pasteboard writes stay on the main actor. `AppModel` is `@MainActor`.
    func copyPath(_ path: String) {
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(path, forType: .string)
    }

    func showInFinder(_ row: ScanRow) {
        Reveal.selectFile(path: row.file.url.path)
    }

    func exportDebugLog() {
        let summary = "Scan child folders: \(scanChildFolders ? "On" : "Off")"
        Task {
            let environment = await Task.detached(priority: .userInitiated) {
                DebugMachine.environment(settings: summary)
            }.value
            let name = DebugLogDocument.fileName(appName: "CueFlux", at: Date())
            DebugLog.shared.record(.lifecycle, "Exporting debug log \(name)")
            let text = DebugLogDocument.document(
                appName: "CueFlux",
                environment: environment,
                logText: DebugLog.shared.recentText(),
                homeDirectory: NSHomeDirectory()
            )
            DebugLogExporter.write(text: text, fileName: name)
        }
    }

    private var resultsSummary: String {
        let total = rows.count
        let flagged = flaggedCount
        if filter == .needsOptimization {
            if total == 1 {
                return "\(flagged) of 1 file needs optimization"
            }
            return "\(flagged) of \(total) files need optimization"
        }
        let files = total == 1 ? "1 file" : "\(total) files"
        let need = flagged == 1 ? "1 needs optimization" : "\(flagged) need optimization"
        return "\(files) · \(need)"
    }

    private func adopt(_ url: URL, bookmark: Data?, recordRecent: Bool) {
        scanTask?.cancel()
        scanTask = nil
        releaseScope()
        let standardized = url.standardizedFileURL
        folder = standardized
        folderAvailable = Self.directoryExists(standardized.path)
        rows = []
        selectedIDs = []
        banner = nil
        currentFolder = ""
        filter = .allFiles
        phase = folderAvailable ? .ready : .unavailable
        if folderAvailable {
            _ = standardized.startAccessingSecurityScopedResource()
            scopedFolder = standardized
        }
        if recordRecent {
            recents = RecentFolderStore.remembering(standardized.path, bookmark: bookmark, in: recents)
            RecentFolderStore.save(recents, to: defaults)
        }
        publish()
    }

    private func releaseScope() {
        scopedFolder?.stopAccessingSecurityScopedResource()
        scopedFolder = nil
    }

    private func banner(for error: Error, checked: Int, total: Int) -> String {
        let gone = folder.map { !Self.directoryExists($0.path) } ?? true
        let unread = error is ScanFolderError
        guard gone || unread else {
            return "Scan stopped. \(checked) of \(max(total, checked)) files were checked."
        }
        let name = volumeName() ?? folder?.lastPathComponent ?? "The volume"
        let remaining = max(total - checked, 0)
        if total > 0 {
            return "Scan stopped: “\(name)” disconnected. \(remaining) files weren't checked."
        }
        return "Scan stopped: “\(name)” disconnected."
    }

    private func volumeName() -> String? {
        guard let folder else { return nil }
        return try? folder.resourceValues(forKeys: [.volumeNameKey]).volumeName
    }

    private func publish() {
        commands.flags = CommandFlags(
            canChooseFolder: !isScanning,
            canScan: folder != nil && folderAvailable && !isScanning,
            isScanning: isScanning,
            canFilter: filterEnabled,
            canCopyPath: !selectedIDs.isEmpty,
            filter: filter,
            recents: recents
        )
    }

    private func logLaunch() {
        let system = ProcessInfo.processInfo.operatingSystemVersionString
        DebugLog.shared.record(.lifecycle, "Launched \(AppVersion.marketing) (\(AppVersion.build)), \(system)")
        DebugLog.shared.record(.lifecycle, "Settings Scan child folders: \(scanChildFolders ? "On" : "Off")")
    }

    private static func bookmarkData(for url: URL) -> Data? {
        try? url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    private static func directoryExists(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    private static func storedColumn(_ defaults: UserDefaults) -> ScanSortColumn {
        let raw = defaults.string(forKey: Keys.sortColumn) ?? ScanSortColumn.name.rawValue
        return ScanSortColumn(rawValue: raw) ?? .name
    }

    private static func storedAscending(_ defaults: UserDefaults) -> Bool {
        if defaults.object(forKey: Keys.sortAscending) == nil { return true }
        return defaults.bool(forKey: Keys.sortAscending)
    }

    static func tildePath(_ path: String) -> String {
        let home = NSHomeDirectory()
        if path == home { return "~" }
        let prefix = home.hasSuffix("/") ? home : home + "/"
        if path.hasPrefix(prefix) {
            return "~/" + path.dropFirst(prefix.count)
        }
        return path
    }

    private enum Keys {
        static let scanChildFolders = "scanChildFolders"
        static let sortColumn = "sortColumn"
        static let sortAscending = "sortAscending"
    }
}
