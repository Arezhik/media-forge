import AppKit
import CueFluxCore
import Foundation
import MediaCore
import MediaUI

/// Menu enablement. Menus observe this, not the whole scan, so a streaming row does not rebuild them
/// more than once per update.
public struct CommandFlags: Equatable {
    public var canChooseFolder = true
    public var canScan = false
    public var isScanning = false
    public var isOptimizing = false
    public var isStopping = false
    public var quitAlertVisible = false
    public var canOptimize = false
    public var canFilter = false
    public var canCopyPath = false
    public var canSelectAllOptimizable = false
    public var canDeselectAll = false
    public var canExportCSV = false
    public var checkedCount = 0
    public var optimizableOnly = false
    public var recents: [RecentFolder] = []

    public init(canChooseFolder: Bool = true,
                canScan: Bool = false,
                isScanning: Bool = false,
                isOptimizing: Bool = false,
                isStopping: Bool = false,
                quitAlertVisible: Bool = false,
                canOptimize: Bool = false,
                canFilter: Bool = false,
                canCopyPath: Bool = false,
                canSelectAllOptimizable: Bool = false,
                canDeselectAll: Bool = false,
                canExportCSV: Bool = false,
                checkedCount: Int = 0,
                optimizableOnly: Bool = false,
                recents: [RecentFolder] = []) {
        self.canChooseFolder = canChooseFolder
        self.canScan = canScan
        self.isScanning = isScanning
        self.isOptimizing = isOptimizing
        self.isStopping = isStopping
        self.quitAlertVisible = quitAlertVisible
        self.canOptimize = canOptimize
        self.canFilter = canFilter
        self.canCopyPath = canCopyPath
        self.canSelectAllOptimizable = canSelectAllOptimizable
        self.canDeselectAll = canDeselectAll
        self.canExportCSV = canExportCSV
        self.checkedCount = checkedCount
        self.optimizableOnly = optimizableOnly
        self.recents = recents
    }
}

@MainActor
public final class CommandState: ObservableObject {
    @Published public var flags = CommandFlags()

    public init() {}
}

/// Scan state for the one main window, plus the one-file optimize run.
@MainActor
public final class AppModel: ObservableObject {
    public let commands = CommandState()

    @Published private(set) var folder: URL?
    @Published private(set) var folderAvailable = false
    @Published private(set) var rows: [ScanRow] = [] { didSet { visibleCache.invalidate() } }
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var banner: String?
    @Published private(set) var currentFolder = ""
    /// Off at each launch. Stays as set across rescans and folder changes until quit.
    @Published private(set) var optimizableOnly = false { didSet { visibleCache.invalidate() } }
    @Published var sortOrder: [ScanRowComparator] { didSet { visibleCache.invalidate() } }
    @Published var selectedIDs: Set<ScanRow.ID> = []
    @Published private(set) var scanChildFolders: Bool
    @Published private(set) var originalsMode: OriginalsMode
    @Published private(set) var cancelFinishesCurrentFile: Bool
    @Published private(set) var recents: [RecentFolder] = []
    @Published private(set) var checks = ScanSelection()
    @Published private(set) var activities: [String: OptimizeActivity] = [:]
    @Published var showsOptimizeSheet = false
    @Published var quitPrompt: OptimizeQuitPrompt?
    @Published private(set) var outcome: OptimizeOutcomeBanner?
    @Published private(set) var optimizeFooter: String?
    @Published private(set) var optimizeFraction: Double?
    @Published private(set) var isOptimizing = false
    @Published private(set) var isStopping = false
    @Published private(set) var noTrashDismissed = false

    private let defaults: UserDefaults
    private let scanner: FolderScanner
    private let optimizeStop = OptimizeStop()
    private let mkcleanControl = MkcleanControl()
    private let optimizeCleanup = OptimizeRunCleanup()
    private var scanTask: Task<Void, Never>?
    private var optimizeTask: Task<Void, Never>?
    private var scopedFolder: URL?
    @Published private(set) var chosenFolderRecord: ChosenFolderRecord?
    private var chosenFolderURL: URL?
    private var optimizeAnotherFolderRoot: String?
    private var stickyOptimized: Set<String> = [] { didSet { visibleCache.invalidate() } }
    private var visibleCache = VisibleRowsCache<ScanRow>()
    private var optimizedPaths: [String] = []
    private var failureDetails: [String] = []
    private var optimizeIndex = 0
    /// Run breadcrumbs: event counters, last mkclean progress tick, and the file being timed.
    private var breadcrumbEmitted = 0
    private var breadcrumbApplied = 0
    private var breadcrumbRefreshes = 0
    private var breadcrumbLastTick: Date?
    private var breadcrumbFile: (path: String, started: Date)?
    private var heartbeatTimer: Timer?
    private var optimizeTotal = 0
    private var optimizedCount = 0
    private var quitAfterStop = false
    private var movedToTrash = false
    private var usedOriginals = false
    private var optimizeOriginals: OriginalsMode = .folder
    private var currentFilePath: String?
    private var fileCounter = OptimizeFileCounter()
    private var refreshGate = ProgressRefreshGate()
    private var scanRefresh = ScanRefreshCoalescer()
    private var scanFlushTask: Task<Void, Never>?
    private var scanBufferLive = false
    private var bufferedRows: [ScanRow] = []
    private var bufferedChecks = ScanSelection()
    private var bufferedPhase: Phase = .idle
    private var bufferedFolder = ""
    private var scanGeneration = 0
    private var pendingProgressEvent: OptimizeEvent?
    private var refreshFlushTask: Task<Void, Never>?
    private var optimizeActivity: NSObjectProtocol?
    private var terminating = false
    private var awaitingTerminateReply = false
    private weak var attachedWindow: NSWindow?
    private var quitKeyMonitor: Any?

    nonisolated static let cancelFinishesCurrentFileKey = "cancelFinishesCurrentFile"

    enum Phase: Equatable {
        case idle
        case ready
        case unavailable
        case counting
        case scanning(checked: Int, total: Int)
        case stopped(checked: Int, total: Int)
        case results
    }

    public init(defaults: UserDefaults = UITestingLaunch.defaults, scanner: FolderScanner = FolderScanner(cache: ScanCache(fileURL: ScanCache.defaultFileURL()))) {
        self.defaults = defaults
        self.scanner = scanner
        let storedChild = defaults.object(forKey: Keys.scanChildFolders) as? Bool
        scanChildFolders = storedChild ?? true
        let migrated = OriginalsMode.migrated(
            newRaw: defaults.string(forKey: OriginalsMode.defaultsKey),
            oldTrashFlag: defaults.object(forKey: OriginalsMode.legacyTrashKey) as? Bool
        )
        originalsMode = migrated
        defaults.set(migrated.rawValue, forKey: OriginalsMode.defaultsKey)
        cancelFinishesCurrentFile = defaults.bool(forKey: Self.cancelFinishesCurrentFileKey)
        sortOrder = [ScanRow.comparator(column: Self.storedColumn(defaults), ascending: Self.storedAscending(defaults))]
        recents = RecentFolderStore.load(from: defaults)
        restoreChosenFolder()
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

    var isBusy: Bool { isScanning || isOptimizing }

    /// True while a scan or an optimize run is still going.
    public var isJobRunning: Bool { isScanning || isOptimizing }

    var checkedCount: Int { checks.checkedCount }

    var checkedBytes: Int64 { checks.checkedBytes }

    var canOptimize: Bool {
        checkedCount > 0 && !isBusy && folderAvailable
    }

    var canSelectAllOptimizable: Bool {
        guard !isBusy else { return false }
        return checks.hasUncheckedOptimizable
    }

    var canDeselectAll: Bool {
        !isBusy && checkedCount > 0
    }

    var showsNoTrashNote: Bool {
        guard originalsMode == .trash, !noTrashDismissed, !isOptimizing, outcome == nil, banner == nil else {
            return false
        }
        switch phase {
        case .results, .stopped:
            break
        default:
            return false
        }
        guard let folder, folderAvailable else { return false }
        return !SystemVolumeTrash.hasTrash(for: folder)
    }

    var noTrashDriveName: String {
        guard let folder else { return "" }
        return VolumeCapacity.name(of: folder)
    }

    var sheetContent: OptimizeSheetContent {
        let files = rows.map(\.file).filter { checks.isChecked($0) }
        let anotherFolder: AnotherFolderSheetInfo? = originalsMode == .chosenFolder ? anotherFolderInfo(files: files) : nil
        return OptimizeSheetBuilder.content(
            files: files,
            originals: originalsMode,
            drive: { url in
                VolumeCapacity.snapshot(for: url, hasTrash: SystemVolumeTrash.hasTrash(for: url))
            },
            anotherFolder: anotherFolder
        )
    }

    var chosenFolderStatus: ChosenFolderStatus {
        ChosenFolderStatus.status(
            chosen: chosenFolderURL,
            scanned: folder,
            caseSensitive: chosenFolderURL.map(Self.volumeIsCaseSensitive) ?? false,
            exists: { Self.directoryExists($0.path) },
            isWritable: { FileManager.default.isWritableFile(atPath: $0.path) },
            displayName: { FileManager.default.displayName(atPath: $0.path) }
        )
    }

    private func anotherFolderInfo(files: [ScannedFile]) -> AnotherFolderSheetInfo {
        AnotherFolderAssembler.info(
            chosenFolder: chosenFolderURL,
            scanned: folder,
            files: files,
            caseSensitive: chosenFolderURL.map(Self.volumeIsCaseSensitive) ?? false,
            exists: { Self.directoryExists($0.path) },
            isWritable: { FileManager.default.isWritableFile(atPath: $0.path) },
            displayName: { FileManager.default.displayName(atPath: $0.path) },
            snapshot: { VolumeCapacity.snapshot(for: $0, hasTrash: false) },
            volumeID: { url in
                (try? url.resourceValues(forKeys: [.volumeURLKey]))?.volume?.standardizedFileURL.path
            }
        )
    }

    private static func volumeIsCaseSensitive(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey]))?.volumeSupportsCaseSensitiveNames ?? false
    }

    func restoreChosenFolder() {
        guard let record = ChosenFolderRecord.load(from: defaults) else { return }
        chosenFolderRecord = record
        var url = URL(fileURLWithPath: record.path)
        if let data = record.bookmark {
            var stale = false
            if let resolved = Self.url(resolvingBookmark: data, stale: &stale) {
                url = resolved
                if stale, let fresh = Self.bookmarkData(for: resolved) {
                    let updated = ChosenFolderRecord(path: resolved.path, bookmark: fresh)
                    updated.save(to: defaults)
                    chosenFolderRecord = updated
                }
            }
        }
        swapChosenFolderScope(to: url)
    }

    /// Called by the Settings chooser after the refusal rule passed.
    func setChosenFolder(_ url: URL) {
        let standardized = url.standardizedFileURL
        let record = ChosenFolderRecord(path: standardized.path, bookmark: Self.bookmarkData(for: standardized))
        record.save(to: defaults)
        chosenFolderRecord = record
        swapChosenFolderScope(to: standardized)
        publish()
    }

    private func swapChosenFolderScope(to url: URL?) {
        chosenFolderURL?.stopAccessingSecurityScopedResource()
        _ = url?.startAccessingSecurityScopedResource()
        chosenFolderURL = url
    }

    var windowTitle: String {
        folder?.lastPathComponent.isEmpty == false ? folder!.lastPathComponent : "CueFlux"
    }

    /// Full path for the strip under the toolbar. Empty until a folder is chosen.
    var folderPathDisplay: String {
        guard let folder else { return "" }
        return Self.tildePath(folder.path)
    }

    var filterEnabled: Bool { !rows.isEmpty }

    var optimizableToggleEnabled: Bool { filterEnabled }

    var optimizableCount: Int { checks.optimizableCount }

    var unreadableCount: Int { checks.unreadableCount }

    var headerCheckState: HeaderCheckState? {
        checks.headerState(rows.map(\.file))
    }

    var showsNothingToOptimize: Bool {
        NothingToOptimize.isShown(
            optimizableOnly: optimizableOnly,
            scanning: isScanning,
            totalRows: rows.count,
            visibleRows: visibleRows.count
        )
    }

    var nothingToOptimizeHiddenLine: String? {
        NothingToOptimize.hiddenUnreadable(count: unreadableCount)
    }

    var optimizableToggleHelp: String {
        OptimizableToggleCopy.help(
            optimizableOnly: optimizableOnly,
            visible: optimizableCount,
            total: rows.count
        )
    }

    var visibleRows: [ScanRow] {
        visibleCache.rows {
            let files = rows.map(\.file).filter(matchesFilter)
            let (column, ascending) = ScanRow.column(in: sortOrder) ?? (.name, true)
            return ScanList.sorted(files, column: column, ascending: ascending).map { ScanRow(file: $0) }
        }
    }

    /// Same rows as `ScanList.filtered`, plus files optimized during this visit to the toggle.
    private func matchesFilter(_ file: ScannedFile) -> Bool {
        guard optimizableOnly else { return true }
        return file.isOptimizable || stickyOptimized.contains(file.id)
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
        if isOptimizing { return optimizeFraction }
        if case let .scanning(checked, total) = phase, total > 0 {
            return Double(checked) / Double(total)
        }
        return nil
    }

    var showsProgress: Bool { progressIndeterminate || progressFraction != nil }

    var progressLabel: String {
        isOptimizing ? "Optimize progress" : "Scan progress"
    }

    var progressValueText: String {
        if isOptimizing {
            let current = min(max(optimizeIndex, 1), max(optimizeTotal, 1))
            return "\(current) of \(optimizeTotal) files"
        }
        if case let .scanning(checked, total) = phase {
            return "\(checked) of \(total) files"
        }
        return "Counting files"
    }

    var noTrashVoiceOver: String {
        let title = NoTrashNote.title(drives: [noTrashDriveName])
        return "Note. \(title) \(NoTrashNote.detail)"
    }

    var footerSummary: String {
        if let optimizeFooter { return optimizeFooter }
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

    public func setOptimizableOnly(_ on: Bool) {
        guard filterEnabled, on != optimizableOnly else { return }
        stickyOptimized = []
        optimizableOnly = on
        publish()
        announce(
            OptimizableToggleCopy.announcement(
                optimizableOnly: on,
                visible: optimizableCount,
                total: rows.count
            )
        )
    }

    func setScanChildFolders(_ on: Bool) {
        guard !isScanning, on != scanChildFolders else { return }
        scanChildFolders = on
        defaults.set(on, forKey: Keys.scanChildFolders)
        DebugLog.shared.record(.lifecycle, "Scan child folders \(on ? "on" : "off")")
        publish()
    }

    func setOriginalsMode(_ mode: OriginalsMode) {
        guard mode != originalsMode else { return }
        originalsMode = mode
        defaults.set(mode.rawValue, forKey: OriginalsMode.defaultsKey)
        DebugLog.shared.record(.lifecycle, "Originals: \(mode.summaryText)")
        publish()
    }

    func setCancelFinishesCurrentFile(_ on: Bool) {
        guard on != cancelFinishesCurrentFile else { return }
        cancelFinishesCurrentFile = on
        defaults.set(on, forKey: Self.cancelFinishesCurrentFileKey)
        DebugLog.shared.record(.lifecycle, "Cancel finishes the current file first \(on ? "on" : "off")")
        publish()
    }

    func setChecked(path: String, _ checked: Bool) {
        guard !isBusy else { return }
        let key = nativePathKey(path)
        guard let file = rows.first(where: { $0.id == key })?.file, file.isOptimizable else { return }
        checks.setChecked(file, checked)
        publish()
    }

    func toggleHighlightedChecks() {
        toggleChecks(ids: selectedIDs)
    }

    func toggleChecks(ids: Set<ScanRow.ID>) {
        guard !isBusy else { return }
        let highlighted = rows.filter { ids.contains($0.id) }.map(\.file)
        checks.toggleHighlighted(highlighted)
        publish()
    }

    public func selectAllOptimizable() {
        guard canSelectAllOptimizable else { return }
        checks.selectAllOptimizable(rows.map(\.file))
        publish()
        announceCheckedCount()
    }

    public func deselectAll() {
        guard canDeselectAll else { return }
        checks.deselectAll()
        publish()
        announce("No files checked")
    }

    /// Same selection and announcement as Select All Optimizable or Deselect All.
    func headerCheckClick() {
        switch headerCheckState {
        case .checked:
            deselectAll()
        case .unchecked, .mixed:
            selectAllOptimizable()
        case nil:
            break
        }
    }

    public func presentOptimizeSheet() {
        guard canOptimize else { return }
        showsOptimizeSheet = true
    }

    func dismissOptimizeSheet() {
        showsOptimizeSheet = false
    }

    func confirmOptimize() {
        let files = rows.map(\.file).filter { checks.isChecked($0) && $0.isOptimizable }
        guard !files.isEmpty, !isBusy else { return }
        showsOptimizeSheet = false
        startOptimize(files)
    }

    func dismissOutcome() {
        outcome = nil
        publish()
    }

    func dismissNoTrashNote() {
        noTrashDismissed = true
        publish()
    }

    func showOptimizedInFinder() {
        let urls = optimizedPaths.map { URL(fileURLWithPath: $0) }
        guard !urls.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    public func showLicenses() {
        guard let url = Bundle.main.url(forResource: "ThirdPartyNotices", withExtension: "txt") else { return }
        NSWorkspace.shared.open(url)
    }

    func persistSort(_ order: [ScanRowComparator]) {
        guard let (column, ascending) = ScanRow.column(in: order) else { return }
        defaults.set(column.rawValue, forKey: Keys.sortColumn)
        defaults.set(ascending, forKey: Keys.sortAscending)
    }

    func setSelection(_ ids: Set<ScanRow.ID>) {
        selectedIDs = ids
        publish()
    }

    public func chooseFolder() {
        guard !isBusy else { return }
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

    public func openRecent(_ recent: RecentFolder) {
        guard !isBusy else { return }
        if let data = recent.bookmark {
            var stale = false
            if let url = Self.url(resolvingBookmark: data, stale: &stale) {
                let bookmark = stale ? Self.bookmarkData(for: url) : data
                adopt(url, bookmark: bookmark, recordRecent: true)
                return
            }
        }
        adopt(URL(fileURLWithPath: recent.path), bookmark: recent.bookmark, recordRecent: true)
    }

    public func clearRecents() {
        recents = []
        RecentFolderStore.save([], to: defaults)
        publish()
    }

    public func scan() {
        guard let folder, folderAvailable, !isBusy else { return }
        let known = Set(rows.map(\.id))
        let previous = checks.checkedPaths
        banner = nil
        outcome = nil
        optimizeFooter = nil
        activities = [:]
        stickyOptimized = []
        optimizedPaths = []
        failureDetails = []
        selectedIDs = []
        scanGeneration += 1
        let generation = scanGeneration
        scanFlushTask?.cancel()
        scanFlushTask = nil
        scanRefresh = ScanRefreshCoalescer()
        scanBufferLive = true
        bufferedRows = []
        bufferedChecks = ScanSelection()
        bufferedPhase = .counting
        bufferedFolder = folder.lastPathComponent
        publish()
        let child = scanChildFolders
        let scanner = self.scanner
        DebugLog.shared.record(.lifecycle, "Scan started")
        scanner.cache?.resetCounters()
        scanTask = Task { @MainActor [weak self] in
            guard let self else { return }
            var checked = 0
            var total = 0
            do {
                for try await event in scanner.scan(folder: folder, scanChildFolders: child) {
                    guard self.scanGeneration == generation else { return }
                    switch event {
                    case .counting:
                        self.bufferedPhase = .counting
                    case let .progress(now, of):
                        checked = now
                        total = of
                        if of == 0 {
                            self.bufferedPhase = .results
                        } else {
                            self.bufferedPhase = .scanning(checked: now, total: of)
                        }
                    case let .file(file):
                        self.bufferedRows.append(ScanRow(file: file))
                        self.bufferedChecks.applyArriving(file, knownPaths: known, previouslyChecked: previous)
                        self.bufferedFolder = file.relativeFolder
                    }
                    self.coalesceScanRefresh()
                }
                guard self.scanGeneration == generation else { return }
                if self.bufferedPhase != .results {
                    self.bufferedPhase = .results
                }
                DebugLog.shared.record(
                    .lifecycle,
                    "Scan finished: \(self.bufferedRows.count) files, \(self.bufferedChecks.optimizableCount) optimizable"
                )
                self.publishScanTerminal()
            } catch is CancellationError {
                guard self.scanGeneration == generation else { return }
                self.bufferedPhase = .stopped(checked: checked, total: max(total, checked))
                DebugLog.shared.record(.lifecycle, "Scan stopped")
                self.publishScanTerminal()
            } catch {
                guard self.scanGeneration == generation else { return }
                self.bufferedPhase = .stopped(checked: checked, total: max(total, checked))
                self.banner = self.banner(for: error, checked: checked, total: total)
                DebugLog.shared.record(.error, "Scan stopped", isError: true)
                self.publishScanTerminal()
            }
            guard self.scanGeneration == generation else { return }
            if let cache = scanner.cache {
                DebugLog.shared.record(.lifecycle, "Scan cache: \(cache.hits) hits, \(cache.misses) re-read")
                DispatchQueue.global(qos: .utility).async {
                    cache.save()
                }
            }
            self.scanTask = nil
        }
    }

    func stopScan() {
        guard isScanning else { return }
        scanTask?.cancel()
    }

    public func stopCurrent() {
        if isOptimizing {
            stopOptimizing()
        } else {
            stopScan()
        }
    }

    func stopOptimizing() {
        guard isOptimizing, !isStopping else { return }
        DebugLog.shared.record(.queue, RunBreadcrumbs.stopRequested)
        if cancelFinishesCurrentFile {
            isStopping = true
            optimizeStop.requestStop()
            refreshOptimizeFooter()
            publish()
            return
        }
        abortOptimize()
    }

    /// Kills mkclean now and keeps the collector, so the row returns to its flagged status.
    private func abortOptimize() {
        optimizeStop.requestAbort()
        mkcleanControl.cancel()
    }

    public func attachMainWindow(_ window: NSWindow) {
        attachedWindow = window
        // Let the window reach the screen first; the prompt shows once per launch.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            self?.presentRelaunchPromptIfNeeded()
        }
    }

    /// After an abnormal exit, offers to email or export the log. No-op after a normal quit.
    private func presentRelaunchPromptIfNeeded() {
        let summary = settingsSummary
        DiagnosticsCapture.shared.presentRelaunchPrompt(window: attachedWindow) {
            let environment = await Task.detached(priority: .userInitiated) {
                DebugMachine.environment(settings: summary)
            }.value
            return DebugLogDocument.document(
                appName: "CueFlux",
                environment: environment,
                logText: DebugLog.shared.recentText(),
                homeDirectory: RealHome.path()
            )
        }
    }

    /// False while optimizing, so the close button shows the quit alert instead of closing.
    public func mainWindowShouldClose() -> Bool {
        if terminating { return true }
        guard isOptimizing else { return true }
        _ = presentQuitAlert()
        return false
    }

    /// A normal close quits. The optimizing path never reaches this until the run has ended.
    public func mainWindowWillClose() {
        guard !terminating else { return }
        terminating = true
        scanTask?.cancel()
        optimizeTask?.cancel()
        DebugLog.shared.record(.lifecycle, "Main window closed; quitting")
        Task { @MainActor in
            NSApp.terminate(nil)
        }
    }

    public func shouldTerminate() -> NSApplication.TerminateReply {
        if terminating { return .terminateNow }
        guard isOptimizing else {
            scanTask?.cancel()
            terminating = true
            return .terminateNow
        }
        if presentQuitAlert() {
            awaitingTerminateReply = true
            return .terminateLater
        }
        return .terminateCancel
    }

    func finishCurrentFileThenQuit() {
        quitPrompt = nil
        quitAfterStop = true
        isStopping = true
        optimizeStop.requestStop()
        refreshOptimizeFooter()
        publish()
        replyToTerminate(false)
    }

    func quitImmediately() {
        quitPrompt = nil
        quitAfterStop = true
        abortOptimize()
        publish()
    }

    func cancelQuitPrompt() {
        quitPrompt = nil
        publish()
        replyToTerminate(false)
    }

    func announce(_ text: String) {
        guard !text.isEmpty else { return }
        NSAccessibility.post(
            element: NSApp as Any,
            notification: .announcementRequested,
            userInfo: [
                .announcement: text,
                .priority: NSAccessibilityPriorityLevel.high.rawValue
            ]
        )
    }

    public func willTerminate() {
        terminating = true
        removeQuitKeyMonitor()
        scanTask?.cancel()
        optimizeTask?.cancel()
        if isOptimizing {
            mkcleanControl.cancel()
            removeActiveOptimizeTemp()
        }
        endOptimizeActivity()
        releaseScope()
        chosenFolderURL?.stopAccessingSecurityScopedResource()
    }

    private func beginOptimizeActivity() {
        guard optimizeActivity == nil else { return }
        optimizeActivity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Optimizing files")
    }

    private func endOptimizeActivity() {
        guard let activity = optimizeActivity else { return }
        ProcessInfo.processInfo.endActivity(activity)
        optimizeActivity = nil
    }

    /// Quit during a run: remove the in-progress temp and any ASCII input alias. Never the original.
    private func removeActiveOptimizeTemp() {
        optimizeCleanup.removeTrackedFiles()
        guard let path = currentFilePath else { return }
        let file = URL(fileURLWithPath: path)
        try? FileManager.default.removeItem(at: OptimizeTemp.url(beside: file))
        CueFluxWorkFiles.removeStale(in: file.deletingLastPathComponent())
    }

    public func copySelectedPaths() {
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

    var canExportCSV: Bool {
        checks.flaggedCount > 0
    }

    /// Every flagged row (End, Missing, Corrupt, Unreadable), ignoring the filter and checkboxes, in the current table sort.
    var flaggedFilesInTableOrder: [ScannedFile] {
        let files = rows.map(\.file).filter { $0.status.isFlagged }
        let (column, ascending) = ScanRow.column(in: sortOrder) ?? (.name, true)
        return ScanList.sorted(files, column: column, ascending: ascending)
    }

    public func exportCSV() {
        guard canExportCSV else { return }
        FlaggedCSVExporter.export(files: flaggedFilesInTableOrder, folderName: folder?.lastPathComponent ?? "")
        DebugLog.shared.record(.lifecycle, "Exported CSV")
    }

    public func exportDebugLog() {
        let summary = settingsSummary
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
                homeDirectory: RealHome.path()
            )
            DebugLogExporter.write(text: text, fileName: name)
        }
    }

    private var resultsSummary: String {
        ResultsFooterText.summary(
            total: rows.count,
            optimizable: optimizableCount,
            unreadable: unreadableCount,
            checked: checkedCount,
            checkedSize: FileSizeText.string(checkedBytes),
            optimizableOnly: optimizableOnly
        )
    }

    private var settingsSummary: String {
        let cancel = cancelFinishesCurrentFile ? "On" : "Off"
        return "Scan child folders: \(scanChildFolders ? "On" : "Off"); Originals: \(originalsMode.summaryText); Cancel finishes the current file first: \(cancel)"
    }

    private func adopt(_ url: URL, bookmark: Data?, recordRecent: Bool) {
        scanTask?.cancel()
        scanTask = nil
        scanGeneration += 1
        scanBufferLive = false
        scanFlushTask?.cancel()
        scanFlushTask = nil
        scanRefresh = ScanRefreshCoalescer()
        releaseScope()
        let standardized = url.standardizedFileURL
        folder = standardized
        folderAvailable = Self.directoryExists(standardized.path)
        rows = []
        checks = ScanSelection()
        activities = [:]
        stickyOptimized = []
        optimizedPaths = []
        failureDetails = []
        outcome = nil
        optimizeFooter = nil
        noTrashDismissed = false
        selectedIDs = []
        banner = nil
        currentFolder = ""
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
        if scanBufferLive {
            scanFlushTask?.cancel()
            scanFlushTask = nil
            scanRefresh.noteImmediatePublish(at: Date())
            rows = bufferedRows
            checks = bufferedChecks
            phase = bufferedPhase
            currentFolder = bufferedFolder
        }
        if isOptimizing { breadcrumbRefreshes += 1 }
        commands.flags = CommandFlags(
            canChooseFolder: !isBusy,
            canScan: folder != nil && folderAvailable && !isBusy,
            isScanning: isScanning,
            isOptimizing: isOptimizing,
            isStopping: isStopping,
            quitAlertVisible: quitPrompt != nil,
            canOptimize: canOptimize,
            canFilter: filterEnabled,
            canCopyPath: !selectedIDs.isEmpty,
            canSelectAllOptimizable: canSelectAllOptimizable,
            canDeselectAll: canDeselectAll,
            canExportCSV: canExportCSV,
            checkedCount: checkedCount,
            optimizableOnly: optimizableOnly,
            recents: recents
        )
    }

    private func noteBreadcrumb(path: String, activity: OptimizeActivity) {
        let name = URL(fileURLWithPath: path).lastPathComponent
        switch activity {
        case .optimizing:
            guard breadcrumbFile?.path != path else { return }
            breadcrumbFile = (path: path, started: Date())
            DebugLog.shared.record(.queue, RunBreadcrumbs.fileStart(name, index: max(optimizeIndex, 1), of: optimizeTotal))
        case .optimized:
            endBreadcrumbFile(path: path, name: name, result: "optimized", isError: false)
        case let .failed(failure):
            endBreadcrumbFile(path: path, name: name, result: "failed (\(failure.tag))", isError: true)
        case .waiting, .verifying:
            break
        }
    }

    private func endBreadcrumbFile(path: String, name: String, result: String, isError: Bool) {
        var seconds = 0.0
        if let file = breadcrumbFile, file.path == path {
            seconds = Date().timeIntervalSince(file.started)
            breadcrumbFile = nil
        }
        DebugLog.shared.record(.queue, RunBreadcrumbs.fileEnd(name, result: result, seconds: seconds), isError: isError)
    }

    /// Every 5 s while optimizing. The emitted/applied gap shows a UI backlog; flat counters show a blocked worker.
    private func startHeartbeat() {
        heartbeatTimer?.invalidate()
        heartbeatTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.logHeartbeat() }
        }
    }

    private func stopHeartbeat() {
        heartbeatTimer?.invalidate()
        heartbeatTimer = nil
    }

    private func logHeartbeat() {
        guard isOptimizing else { return }
        let sinceTick = breadcrumbLastTick.map { Date().timeIntervalSince($0) }
        DebugLog.shared.record(
            .queue,
            RunBreadcrumbs.heartbeat(
                emitted: breadcrumbEmitted,
                applied: breadcrumbApplied,
                refreshes: breadcrumbRefreshes,
                secondsSinceTick: sinceTick,
                mainLag: DiagnosticsCapture.shared.mainQueueLag
            )
        )
    }

    /// One line for the clean-exit marker's run-state snapshot.
    public var diagnosticsState: String {
        if isOptimizing {
            let current = min(max(optimizeIndex, 1), max(optimizeTotal, 1))
            return "optimizing \(current) of \(optimizeTotal)\(isStopping ? ", stopping" : "")"
        }
        if case let .scanning(checked, total) = phase {
            return "scanning \(checked) of \(total)"
        }
        return "idle"
    }

    private func logLaunch() {
        let system = ProcessInfo.processInfo.operatingSystemVersionString
        DebugLog.shared.record(.lifecycle, "Launched \(AppVersion.marketing) (\(AppVersion.build)), \(system)")
        DebugLog.shared.record(.lifecycle, "Settings \(settingsSummary)")
    }

    /// Security-scoped bookmark when the app is sandboxed. A plain bookmark when
    /// `.withSecurityScope` fails, which is the unsandboxed MediaForge host.
    private static func bookmarkData(for url: URL) -> Data? {
        if let scoped = try? url.bookmarkData(
            options: [.withSecurityScope],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        ) {
            return scoped
        }
        return try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    private static func url(resolvingBookmark data: Data, stale: inout Bool) -> URL? {
        if let scoped = try? URL(
            resolvingBookmarkData: data,
            options: [.withSecurityScope],
            relativeTo: nil,
            bookmarkDataIsStale: &stale
        ) {
            return scoped
        }
        stale = false
        return try? URL(
            resolvingBookmarkData: data,
            options: [],
            relativeTo: nil,
            bookmarkDataIsStale: &stale
        )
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

    private func startOptimize(_ files: [ScannedFile]) {
        optimizeStop.reset()
        activities = [:]
        failureDetails = []
        optimizedPaths = []
        movedToTrash = false
        usedOriginals = false
        optimizeOriginals = originalsMode
        optimizedCount = 0
        optimizeIndex = 0
        fileCounter.beginRun()
        currentFilePath = nil
        resetProgressRefresh()
        optimizeTotal = files.count
        outcome = nil
        isStopping = false
        quitAfterStop = false
        isOptimizing = true
        beginOptimizeActivity()
        optimizeFraction = 0
        optimizeFooter = OptimizeFooter.optimizing(1, of: files.count, name: files.first?.name ?? "")
        for file in files {
            activities[file.id] = .waiting
        }
        publish()
        let runner = makeRunner()
        let originals = optimizeOriginals
        var anotherFolderTarget: ChosenFolderTarget?
        optimizeAnotherFolderRoot = nil
        if originals == .chosenFolder, let scanned = folder, let chosen = chosenFolderURL, chosenFolderStatus.isReady {
            let target = ChosenFolderTarget(
                scannedRoot: scanned,
                chosenFolder: chosen,
                caseSensitive: Self.volumeIsCaseSensitive(chosen)
            )
            anotherFolderTarget = target
            optimizeAnotherFolderRoot = target
                .destinationRoot(volumeName: FileManager.default.displayName(atPath: scanned.path)).path
        }
        let destinationTarget = anotherFolderTarget
        breadcrumbEmitted = 0
        breadcrumbApplied = 0
        breadcrumbRefreshes = 0
        breadcrumbLastTick = nil
        breadcrumbFile = nil
        startHeartbeat()
        let firstPath = files.first?.url.path ?? ""
        let originalsText = originals.summaryText
        optimizeTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let kind = await runner.gate.decision(for: firstPath).kind
            DebugLog.shared.record(
                .queue,
                RunBreadcrumbs.runStart(fileCount: files.count, originals: originalsText, volumeKind: kind.rawValue)
            )
            let stream = runner.run(files: files, originals: originals, destination: destinationTarget)
            var iterator = stream.makeAsyncIterator()
            while let event = await iterator.next() {
                if Task.isCancelled { break }
                self.breadcrumbEmitted += 1
                if case .update(_, .optimizing) = event {
                    self.breadcrumbLastTick = Date()
                }
                self.apply(event)
            }
            self.stopHeartbeat()
            self.completeOptimizeTask()
        }
    }

    private func makeRunner() -> OptimizeRunner {
        let override = ProcessInfo.processInfo.environment["CUEFLUX_MKCLEAN"]
        let bundled = MkcleanLocation.bundledPath(bundleURL: Bundle.main.bundleURL) { path in
            FileManager.default.isExecutableFile(atPath: path)
        }
        let path = override.flatMap { FileManager.default.isExecutableFile(atPath: $0) ? $0 : nil } ?? bundled
        let mkclean: any MkcleanRunning
        if let path {
            mkclean = ProcessMkcleanRunner(executable: path, control: mkcleanControl)
        } else {
            mkclean = UnavailableMkclean()
        }
        return OptimizeRunner(
            mkclean: mkclean,
            gate: VolumeReadGate(),
            environment: OptimizeEnvironment(
                freeBytes: { VolumeCapacity.freeBytes(at: $0) },
                hasTrash: { SystemVolumeTrash.hasTrash(for: $0) },
                trash: { try SystemVolumeTrash.trash($0) },
                volumeName: { VolumeCapacity.name(of: $0) }
            ),
            stop: optimizeStop,
            cleanup: optimizeCleanup
        )
    }

    private func completeOptimizeTask() {
        endOptimizeActivity()
        resetProgressRefresh()
        noteStoppedIfNeeded()
        optimizeTask = nil
        let shouldQuit = quitAfterStop
        quitAfterStop = false
        publish()
        if terminating { return }
        if awaitingTerminateReply {
            replyToTerminate(shouldQuit)
            return
        }
        if shouldQuit {
            terminating = true
            NSApp.terminate(nil)
        }
    }

    private func noteStoppedIfNeeded() {
        guard isOptimizing else { return }
        clearTransientActivities()
        optimizeFooter = OptimizeFooter.stopped(optimized: optimizedCount, of: optimizeTotal)
        isOptimizing = false
        endOptimizeActivity()
        isStopping = false
        optimizeFraction = nil
    }

    @discardableResult
    private func presentQuitAlert() -> Bool {
        NSApp.activate()
        guard let window = resolvedMainWindow() else { return false }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        guard window.attachedSheet == nil else { return false }
        let prompt = OptimizeQuitPrompt.make(
            fileName: optimizeRunName(),
            stopAlreadyPending: isStopping || quitAfterStop
        )
        quitPrompt = prompt
        publish()
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = prompt.title
        alert.informativeText = prompt.message
        alert.addButton(withTitle: "Finish Current File")
        alert.addButton(withTitle: "Quit")
        alert.addButton(withTitle: "Cancel")
        alert.buttons[1].keyEquivalent = ""
        alert.buttons[2].keyEquivalent = "\u{1b}"
        alert.window.identifier = NSUserInterfaceItemIdentifier("cueflux.quitAlert")
        alert.buttons[0].setAccessibilityIdentifier("cueflux.quitAlert.finish")
        alert.buttons[1].setAccessibilityIdentifier("cueflux.quitAlert.quit")
        alert.buttons[2].setAccessibilityIdentifier("cueflux.quitAlert.cancel")
        installQuitPeriodMonitor()
        alert.beginSheetModal(for: window) { [weak self] response in
            let index = response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
            Task { @MainActor in
                self?.answerQuit(index)
            }
        }
        return true
    }

    private func answerQuit(_ index: Int) {
        removeQuitKeyMonitor()
        switch index {
        case 0:
            finishCurrentFileThenQuit()
        case 1:
            quitImmediately()
        default:
            cancelQuitPrompt()
        }
    }

    private func replyToTerminate(_ quit: Bool) {
        guard awaitingTerminateReply else { return }
        awaitingTerminateReply = false
        if quit { terminating = true }
        NSApp.reply(toApplicationShouldTerminate: quit)
    }

    private func resolvedMainWindow() -> NSWindow? {
        if let attachedWindow { return attachedWindow }
        let identifier = UITestingLaunch.mainWindowID
        if let match = NSApp.windows.first(where: { $0.identifier?.rawValue == identifier }) {
            return match
        }
        return NSApp.windows.first { $0.isVisible && $0.canBecomeMain }
    }

    private func installQuitPeriodMonitor() {
        removeQuitKeyMonitor()
        quitKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let commandPeriod = event.modifierFlags.contains(.command) && event.charactersIgnoringModifiers == "."
            guard commandPeriod else { return event }
            Task { @MainActor in
                self?.closeQuitSheetAsCancel()
            }
            return nil
        }
    }

    private func closeQuitSheetAsCancel() {
        guard quitPrompt != nil, let window = resolvedMainWindow(), let sheet = window.attachedSheet else { return }
        window.endSheet(sheet, returnCode: .alertThirdButtonReturn)
    }

    private func removeQuitKeyMonitor() {
        if let quitKeyMonitor {
            NSEvent.removeMonitor(quitKeyMonitor)
        }
        quitKeyMonitor = nil
    }

    private func announceCheckedCount() {
        let count = checkedCount
        if count == 0 {
            announce("No files checked")
        } else if count == 1 {
            announce("1 file checked")
        } else {
            announce("\(count) files checked")
        }
    }

    private func apply(_ event: OptimizeEvent) {
        if case let .update(path, .optimizing(_)) = event {
            let isNewFile = fileCounter.currentPath != nativePathKey(path)
            switch refreshGate.offer(at: Date(), force: isNewFile) {
            case .apply:
                pendingProgressEvent = nil
            case .wait:
                pendingProgressEvent = event
                return
            case let .schedule(delay):
                pendingProgressEvent = event
                scheduleProgressFlush(after: delay)
                return
            }
        } else {
            cancelPendingProgress()
        }
        applyNow(event)
    }

    private func applyNow(_ event: OptimizeEvent) {
        breadcrumbApplied += 1
        switch event {
        case let .update(path, activity):
            let key = nativePathKey(path)
            activities[key] = activity
            switch activity {
            case let .optimizing(progress):
                noteOptimizing(path: key, progress: progress)
            case .verifying:
                refreshOptimizeFooter()
            case .optimized:
                markOptimized(key)
            case let .failed(failure):
                failureDetails.append(failure.detail)
            case .waiting:
                break
            }
            noteBreadcrumb(path: key, activity: activity)
        case .log:
            break
        case let .stopped(optimized, total):
            clearTransientActivities()
            DebugLog.shared.record(.queue, RunBreadcrumbs.stopped(optimized: optimized, total: total))
            optimizeFooter = OptimizeFooter.stopped(optimized: optimized, of: total)
            isOptimizing = false
            endOptimizeActivity()
            isStopping = false
            optimizeFraction = nil
        case let .finished(optimized, failed, total, trash, originals):
            DebugLog.shared.record(.queue, RunBreadcrumbs.finished(optimized: optimized, failed: failed, total: total))
            movedToTrash = trash
            usedOriginals = originals
            optimizeFooter = nil
            isOptimizing = false
            endOptimizeActivity()
            isStopping = false
            optimizeFraction = nil
            if failed > 0 {
                outcome = OptimizeOutcomeBanner(
                    kind: .error,
                    title: OptimizeOutcomeCopy.errorTitle(failed: failed, total: total),
                    detail: OptimizeOutcomeCopy.errorDetail(reasons: failureDetails)
                )
            } else if optimized > 0 {
                outcome = OptimizeOutcomeBanner(
                    kind: .success,
                    title: OptimizeOutcomeCopy.successTitle(count: optimized),
                    detail: OptimizeOutcomeCopy.successDetail(
                        movedToTrash: trash,
                        usedOriginals: originals,
                        replaced: optimizeOriginals == .replace,
                        anotherFolderRoot: optimizeOriginals == .chosenFolder ? optimizeAnotherFolderRoot : nil
                    )
                )
            }
        }
        publish()
    }

    private func scheduleProgressFlush(after delay: TimeInterval) {
        refreshFlushTask?.cancel()
        refreshFlushTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.flushPendingProgress()
        }
    }

    private func flushPendingProgress() {
        refreshFlushTask = nil
        refreshGate.flushed(at: Date())
        let event = pendingProgressEvent
        pendingProgressEvent = nil
        if let event {
            applyNow(event)
        }
    }

    private func cancelPendingProgress() {
        refreshFlushTask?.cancel()
        refreshFlushTask = nil
        pendingProgressEvent = nil
    }

    private func resetProgressRefresh() {
        cancelPendingProgress()
        refreshGate.reset()
    }

    private func noteOptimizing(path: String, progress: OptimizeProgress?) {
        optimizeIndex = fileCounter.note(path: path)
        currentFilePath = path
        let completed = max(optimizeIndex - 1, 0)
        optimizeFraction = OptimizeBars.windowFraction(
            completedFiles: completed,
            fileFraction: progress?.fraction ?? 0,
            fileCount: optimizeTotal
        )
        refreshOptimizeFooter()
    }

    private func markOptimized(_ path: String) {
        let key = nativePathKey(path)
        optimizedCount += 1
        checks.noteOptimized(path: key)
        if optimizableOnly {
            stickyOptimized.insert(key)
        }
        if !optimizedPaths.contains(key) {
            optimizedPaths.append(key)
        }
        if let index = rows.firstIndex(where: { $0.id == key }) {
            var file = rows[index].file
            file.status = .front
            rows[index] = ScanRow(file: file)
        }
    }

    private func clearTransientActivities() {
        for (path, activity) in activities {
            switch activity {
            case .waiting, .optimizing, .verifying:
                activities[path] = nil
            case .optimized, .failed:
                break
            }
        }
    }

    private func optimizeRunName() -> String {
        if let currentFilePath, let name = rows.first(where: { $0.id == currentFilePath })?.file.name {
            return name
        }
        return rows.first?.file.name ?? "the file"
    }

    private func refreshOptimizeFooter() {
        let name = optimizeRunName()
        if isStopping {
            optimizeFooter = OptimizeFooter.finishing(name, optimized: optimizedCount, of: optimizeTotal)
        } else {
            let current = max(optimizeIndex, 1)
            optimizeFooter = OptimizeFooter.optimizing(current, of: optimizeTotal, name: name)
        }
    }

    /// Per-file arrivals and scan progress share one refresh per tenth of a second.
    private func coalesceScanRefresh() {
        switch scanRefresh.receive(.incremental, at: Date()) {
        case .publish:
            publish()
        case .skip:
            break
        case let .schedule(after):
            scheduleScanFlush(after: after)
        }
    }

    private func scheduleScanFlush(after delay: TimeInterval) {
        scanFlushTask?.cancel()
        scanFlushTask = Task { @MainActor [weak self] in
            let nanoseconds = UInt64(max(delay, 0) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: nanoseconds)
            guard let self, !Task.isCancelled else { return }
            self.flushScheduledScanRefresh()
        }
    }

    private func flushScheduledScanRefresh() {
        scanFlushTask = nil
        guard scanBufferLive else { return }
        if case .publish = scanRefresh.flushed(at: Date()) {
            publish()
        }
    }

    /// Scan finished, stopped, or failed. Drops a pending grouped refresh and shows the final rows.
    private func publishScanTerminal() {
        _ = scanRefresh.receive(.terminal, at: Date())
        scanFlushTask?.cancel()
        scanFlushTask = nil
        publish()
        scanBufferLive = false
    }
}

struct OptimizeOutcomeBanner: Equatable {
    enum Kind: Equatable {
        case success
        case error
    }

    var kind: Kind
    var title: String
    var detail: String
}

private struct UnavailableMkclean: MkcleanRunning {
    func run(
        input: URL,
        output: URL,
        onProgress: @escaping @Sendable (OptimizeProgress) -> Void
    ) async throws -> MkcleanRunResult {
        _ = input
        _ = output
        _ = onProgress
        let launch = MkcleanInvocation.launch(input: input, output: output)
        return MkcleanRunResult(status: 1, arguments: launch.arguments)
    }
}
