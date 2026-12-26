import AppKit
import CueFluxMojaveCore
import Foundation

/// Menu enablement. Menus observe this, not the whole scan, so a streaming row does not rebuild them
/// more than once per update.
struct CommandFlags: Equatable {
    var canChooseFolder = true
    var canScan = false
    var isScanning = false
    var isOptimizing = false
    var isStopping = false
    var quitAlertVisible = false
    var canOptimize = false
    var canFilter = false
    var canCopyPath = false
    var canSelectAllOptimizable = false
    var canDeselectAll = false
    var canExportCSV = false
    var checkedCount = 0
    var optimizableOnly = false
    var recents: [RecentFolder] = []
}

final class CommandState {
    var onChange: (() -> Void)?
    var flags = CommandFlags() { didSet { onChange?() } }
}

/// Scan state for the one main window, plus the one-file optimize run.
final class AppModel {
    var onChange: (() -> Void)?
    let commands = CommandState()

    private(set) var folder: URL? { didSet { noteFullTablePaint() } }
    private(set) var folderAvailable = false { didSet { noteFullTablePaint() } }
    private(set) var rows: [ScanRow] = [] { didSet { visibleCache.invalidate(); noteFullTablePaint() } }
    private(set) var phase: Phase = .idle { didSet { noteFullTablePaint() } }
    private(set) var banner: String? { didSet { onChange?() } }
    private(set) var currentFolder = "" { didSet { onChange?() } }
    /// Off at each launch. Stays as set across rescans and folder changes until quit.
    private(set) var optimizableOnly = false { didSet { visibleCache.invalidate(); noteFullTablePaint() } }
    var sortOrder: [KeyPathComparator<ScanRow>] { didSet { visibleCache.invalidate(); noteFullTablePaint() } }
    var selectedIDs: Set<ScanRow.ID> = [] { didSet { noteFullTablePaint() } }
    private(set) var scanChildFolders: Bool { didSet { onChange?() } }
    private(set) var originalsMode: OriginalsMode { didSet { onChange?() } }
    private(set) var cancelFinishesCurrentFile: Bool { didSet { onChange?() } }
    private(set) var recents: [RecentFolder] = [] { didSet { noteFullTablePaint() } }
    private(set) var checks = ScanSelection() { didSet { noteFullTablePaint() } }
    /// One assignment notifies once. `willSet` picks a full reload or a single row before that notification.
    private(set) var activities: [String: OptimizeActivity] = [:] {
        willSet { applyActivityPaint(from: activities, to: newValue) }
        didSet { onChange?() }
    }
    var showsOptimizeSheet = false { didSet { onChange?() } }
    var quitPrompt: OptimizeQuitPrompt? { didSet { onChange?() } }
    private(set) var outcome: OptimizeOutcomeBanner? { didSet { onChange?() } }
    private(set) var optimizeFooter: String? { didSet { onChange?() } }
    private(set) var optimizeFraction: Double? { didSet { onChange?() } }
    private(set) var isOptimizing = false { didSet { onChange?() } }
    private(set) var isStopping = false { didSet { onChange?() } }
    private(set) var noTrashDismissed = false { didSet { onChange?() } }

    private let defaults: UserDefaults
    private let scanner: FolderScanner
    private let optimizeStop = OptimizeStop()
    private let mkcleanControl = MkcleanControl()
    private var scanCancel: FolderScanCancel?
    private var optimizeStopFlag: OptimizeStop?
    private var scopedFolder: URL?
    private var scopedChosenFolder: URL?
    private var chosenFolderRecord: ChosenFolderRecord? {
        didSet { onChange?() }
    }
    private var stickyOptimized: Set<String> = [] { didSet { visibleCache.invalidate() } }
    private var visibleCache = VisibleRowsCache<ScanRow>()
    private var optimizedPaths: [String] = []
    private var failureDetails: [String] = []
    private var numbering = OptimizeFileNumbering()
    /// Run breadcrumbs: counters shared with the worker queue, and the file being timed.
    private let runTally = RunEventTally()
    private var breadcrumbFile: (path: String, started: Date)?
    private let heartbeatPump = HeartbeatPump()
    /// Skips repeating volume lookups while a scan or run is in progress.
    private var telemetryVolumeStamp = ""
    private var optimizeTotal = 0
    private var optimizedCount = 0
    private var quitAfterStop = false
    private var movedToTrash = false
    private var usedOriginals = false
    private var optimizeOriginals: OriginalsMode = .folder
    /// Tilde-abbreviated originals destination shown on the success banner. Set only for another folder.
    private var optimizeDestinationRoot: String?
    /// True while a progress or verify event is applied, including `publish()`, so those refreshes coalesce.
    private var ordinaryProgressTick = false
    /// True while a scan file or progress event is applied. The finish callback stays immediate.
    private var scanProgressTick = false
    private var activityToken: NSObjectProtocol?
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

    init(defaults: UserDefaults = UserDefaults.standard, scanner: FolderScanner = FolderScanner(cache: ScanCache(fileURL: ScanCache.defaultFileURL()))) {
        self.defaults = defaults
        optimizeStopFlag = optimizeStop
        self.scanner = scanner
        let storedChild = defaults.object(forKey: Keys.scanChildFolders) as? Bool
        scanChildFolders = storedChild ?? true
        let migrated = OriginalsMode.migrated(
            newRaw: defaults.string(forKey: OriginalsMode.defaultsKey),
            oldTrashFlag: defaults.object(forKey: OriginalsMode.legacyTrashKey) as? Bool
        )
        originalsMode = migrated
        defaults.set(migrated.rawValue, forKey: OriginalsMode.defaultsKey)
        chosenFolderRecord = ChosenFolderRecord.load(from: defaults)
        cancelFinishesCurrentFile = defaults.bool(forKey: Self.cancelFinishesCurrentFileKey)
        sortOrder = [ScanRow.comparator(column: Self.storedColumn(defaults), ascending: Self.storedAscending(defaults))]
        recents = RecentFolderStore.load(from: defaults)
        resolveChosenFolderBookmark()
        publish()
        if let input = Optional<URL>.none {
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

    var checkedCount: Int { checks.checkedCount }

    var checkedBytes: Int64 { checks.checkedBytes }

    var canOptimize: Bool {
        checkedCount > 0 && !isBusy && folderAvailable
    }

    var canSelectAllOptimizable: Bool {
        guard !isBusy else { return false }
        return checks.optimizableCount > checks.checkedCount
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
        if originalsMode == .chosenFolder {
            let destination = anotherFolderDestinationSnapshot()
            let volumeID: @Sendable (URL) -> String? = { url in
                ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.systemNumber] as? NSNumber).map { "\($0)" }
            }
            return OptimizeSheetBuilder.content(
                files: files,
                originals: originalsMode,
                chosenFolder: chosenFolderURL,
                scannedRoot: folder,
                anotherFolderStatus: anotherFolderStatus,
                destination: destination,
                volumeID: volumeID
            ) { url in
                VolumeCapacity.snapshot(for: url, hasTrash: SystemVolumeTrash.hasTrash(for: url))
            }
        }
        return OptimizeSheetBuilder.content(files: files, originals: originalsMode) { url in
            VolumeCapacity.snapshot(for: url, hasTrash: SystemVolumeTrash.hasTrash(for: url))
        }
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
        return file.isOptimizable || stickyOptimized.contains(file.pathKey)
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
            let current = numbering.displayIndex(total: optimizeTotal)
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

    func setOptimizableOnly(_ on: Bool) {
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

    /// Saved path of the chosen originals folder. Kept when the folder is unavailable and when the mode changes.
    var chosenFolderPath: String? {
        chosenFolderRecord?.path
    }

    /// Recomputed from the mode's saved folder, the scanned folder, and the volume.
    var anotherFolderStatus: AnotherFolderStatus {
        let chosen = chosenFolderURL
        return AnotherFolderStatus.status(
            chosen: chosen,
            scanned: folder,
            caseSensitive: Self.volumeIsCaseSensitive(chosen ?? folder),
            exists: { Self.directoryExists($0.path) },
            isWritable: { FileManager.default.isWritableFile(atPath: $0.path) },
            displayName: { Self.folderDisplayName($0) }
        )
    }

    /// Nil means the folder was saved with a new bookmark. A refusal saves nothing.
    func chooseOriginalsFolder(_ url: URL) -> AnotherFolderRefusal? {
        let chosen = url.standardizedFileURL
        if let scanned = folder,
           let refusal = AnotherFolderRefusal.refusal(
               scanned: scanned,
               chosen: chosen,
               caseSensitive: Self.volumeIsCaseSensitive(chosen)
           ) {
            return refusal
        }
        let bookmark = Self.bookmarkData(for: chosen)
        let record = ChosenFolderRecord(path: chosen.path, bookmark: bookmark)
        scopedChosenFolder?.stopAccessingSecurityScopedResource()
        scopedChosenFolder = nil
        if Self.directoryExists(chosen.path) {
            _ = chosen.startAccessingSecurityScopedResource()
            scopedChosenFolder = chosen
        }
        record.save(to: defaults)
        chosenFolderRecord = record
        return nil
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
        guard let file = rows.first(where: { $0.file.pathKey == key })?.file, file.isOptimizable else { return }
        checks.setChecked(path: key, checked, size: file.size)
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

    func selectAllOptimizable() {
        guard canSelectAllOptimizable else { return }
        checks.selectAllOptimizable(rows.map(\.file))
        publish()
        announceCheckedCount()
    }

    func deselectAll() {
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

    func presentOptimizeSheet() {
        guard canOptimize else { return }
        showsOptimizeSheet = true
    }

    func dismissOptimizeSheet() {
        showsOptimizeSheet = false
    }

    func confirmOptimize() {
        let files = rows.map(\.file).filter { checks.isChecked($0) && $0.isOptimizable }
        guard !files.isEmpty, !isBusy else { return }
        if originalsMode == .chosenFolder {
            let content = sheetContent
            if content.blocked {
                publish()
                return
            }
        }
        showsOptimizeSheet = false
        startOptimize(files)
    }

    func dismissOutcome() {
        outcome = nil
        publish()
    }

    func dismissBanner() {
        guard banner != nil else { return }
        banner = nil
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

    func showLicenses() {
        guard let url = Bundle.main.url(forResource: "ThirdPartyNotices", withExtension: "txt") else { return }
        NSWorkspace.shared.open(url)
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

    func openRecent(_ recent: RecentFolder) {
        guard !isBusy else { return }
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
        guard let folder, folderAvailable, !isBusy else { return }
        var known = Set<String>()
        known.reserveCapacity(rows.count)
        for row in rows {
            known.insert(row.file.pathKey)
        }
        let previous = checks.checkedPaths
        banner = nil
        outcome = nil
        optimizeFooter = nil
        rows = []
        checks = ScanSelection()
        activities = [:]
        stickyOptimized = []
        optimizedPaths = []
        failureDetails = []
        selectedIDs = []
        currentFolder = folder.lastPathComponent
        phase = .counting
        publish()
        let child = scanChildFolders
        let scanner = self.scanner
        DebugLog.shared.record(.lifecycle, "Scan started")
        scanner.cache?.resetCounters()
        final class ScanTally {
            var checked = 0
            var total = 0
        }
        let tally = ScanTally()
        scanCancel = scanner.scan(folder: folder, scanChildFolders: child, onEvent: { [weak self] event in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.scanProgressTick = true
                defer { self.scanProgressTick = false }
                switch event {
                case .counting:
                    self.phase = .counting
                case let .progress(now, of):
                    tally.checked = now
                    tally.total = of
                    if of == 0 {
                        self.phase = .results
                    } else {
                        self.phase = .scanning(checked: now, total: of)
                    }
                case let .file(file):
                    self.rows.append(ScanRow(file: file))
                    self.checks.applyArriving(file, knownPaths: known, previouslyChecked: previous)
                    self.currentFolder = file.relativeFolder
                }
                self.publish()
            }
        }, onFinish: { [weak self] error in
            DispatchQueue.main.async {
                guard let self = self else { return }
                let checked = tally.checked
                let total = tally.total
                if let error {
                    if error is MojaveCancelled {
                        self.phase = .stopped(checked: checked, total: max(total, checked))
                        DebugLog.shared.record(.lifecycle, "Scan stopped")
                    } else {
                        self.phase = .stopped(checked: checked, total: max(total, checked))
                        self.banner = self.banner(for: error, checked: checked, total: total)
                        DebugLog.shared.record(.error, "Scan stopped", isError: true)
                    }
                } else {
                    if self.phase != .results {
                        self.phase = .results
                    }
                    DebugLog.shared.record(
                        .lifecycle,
                        "Scan finished: \(self.rows.count) files, \(self.optimizableCount) optimizable"
                    )
                }
                if let cache = scanner.cache {
                    DebugLog.shared.record(.lifecycle, "Scan cache: \(cache.hits) hits, \(cache.misses) re-read")
                    DispatchQueue.global(qos: .utility).async { cache.save() }
                }
                self.scanCancel = nil
                self.publish()
            }
        })
    }

    func stopScan() {
        guard isScanning else { return }
        scanCancel?.cancel()
    }

    func stopCurrent() {
        if isOptimizing {
            stopOptimizing()
        } else {
            stopScan()
        }
    }

    func stopOptimizing() {
        guard isOptimizing, !isStopping else { return }
        DebugLog.shared.record(.queue, BreadcrumbText.stopAsked)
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

    func attachMainWindow(_ window: NSWindow) {
        attachedWindow = window
        // Let the window reach the screen first; the prompt shows once per launch.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            self?.presentRelaunchPromptIfNeeded()
        }
    }

    /// After an abnormal exit, offers to email or export the log. No-op after a normal quit.
    private func presentRelaunchPromptIfNeeded() {
        let summary = settingsSummary
        RunDiagnostics.shared.presentRelaunchPrompt(window: attachedWindow) { done in
            DispatchQueue.global(qos: .userInitiated).async {
                let environment = DebugMachine.environment(settings: summary)
                DispatchQueue.main.async {
                    done(DebugLogDocument.document(
                        appName: "CueFlux",
                        environment: environment,
                        logText: DebugLog.shared.recentText(),
                        homeDirectory: DiagnosticsPaths.realHome()
                    ))
                }
            }
        }
    }

    /// False while optimizing, so the close button shows the quit alert instead of closing.
    func mainWindowShouldClose() -> Bool {
        if terminating { return true }
        guard isOptimizing else { return true }
        _ = presentQuitAlert()
        return false
    }

    /// A normal close quits. The optimizing path never reaches this until the run has ended.
    func mainWindowWillClose() {
        guard !terminating else { return }
        terminating = true
        scanCancel?.cancel()
        optimizeStopFlag?.requestAbort()
        DebugLog.shared.record(.lifecycle, "Main window closed; quitting")
        DispatchQueue.main.async {
            NSApp.terminate(nil)
        }
    }

    func shouldTerminate() -> NSApplication.TerminateReply {
        if terminating { return .terminateNow }
        guard isOptimizing else {
            scanCancel?.cancel()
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

    /// Progress ticks coalesce. User actions and terminal events draw immediately.
    func takeImmediateRefresh() -> Bool {
        !ordinaryProgressTick && !scanProgressTick
    }

    enum TablePaint: Equatable {
        case full
        case rows(Set<String>, recountHeader: Bool)
    }

    /// Grows until the window draws it. A full request is not replaced by a later progress tick.
    private var pendingRedraw = PendingTableRedraw()
    /// While a progress or verify row update is applied, follow-up edits in that change stay row-scoped.
    /// Finished and failed assignments clear this so status and checks reload the whole list.
    private var preserveRowPaint = false

    func currentTablePaint() -> TablePaint {
        switch pendingRedraw.take() {
        case .full:
            return .full
        case let .rows(keys, recountHeader):
            return .rows(keys, recountHeader: recountHeader)
        }
    }

    private func noteFullTablePaint() {
        if !preserveRowPaint {
            pendingRedraw.noteFull()
        }
        onChange?()
    }

    private func applyActivityPaint(from old: [String: OptimizeActivity], to new: [String: OptimizeActivity]) {
        let plan = ActivityRefreshPlanning.plan(old: old, new: new)
        guard !plan.changedKeys.isEmpty else { return }
        pendingRedraw.note(plan: plan)
        preserveRowPaint = plan.rowScoped
    }

    /// Run start and run stop. Kept until `currentTablePaint()` draws it.
    private func resetPendingRedraw() {
        pendingRedraw.resetFull()
        preserveRowPaint = false
    }

    private func beginOptimizeActivity() {
        guard activityToken == nil else { return }
        activityToken = ProcessInfo.processInfo.beginActivity(
            options: .userInitiated,
            reason: "Optimizing MKV files"
        )
    }

    private func endOptimizeActivity() {
        guard let token = activityToken else { return }
        activityToken = nil
        ProcessInfo.processInfo.endActivity(token)
    }

    func willTerminate() {
        mkcleanControl.cancel()
        endOptimizeActivity()
        mkcleanControl.removeArtifacts()
        if let path = numbering.currentPath {
            let source = URL(fileURLWithPath: path)
            try? FileManager.default.removeItem(at: OptimizeTemp.url(beside: source))
            MkcleanAliases.sweep(directory: source.deletingLastPathComponent())
        }
        terminating = true
        removeQuitKeyMonitor()
        scanCancel?.cancel()
        optimizeStopFlag?.requestAbort()
        releaseScope()
        releaseChosenScope()
    }

    func copySelectedPaths() {
        let paths = rows.filter { selectedIDs.contains($0.id) }.map(\.file.url.path)
        guard !paths.isEmpty else { return }
        copyPath(paths.joined(separator: "\n"))
    }

    /// Pasteboard writes stay on the main thread.
    func copyPath(_ path: String) {
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(path, forType: .string)
    }

    func showInFinder(_ row: ScanRow) {
        Reveal.selectFile(path: row.file.url.path)
    }

    var canExportCSV: Bool { checks.flaggedCount > 0 }

    /// Every flagged row (End, Missing, Corrupt, Unreadable), ignoring the filter and checkboxes, in the current table sort.
    var flaggedFilesInTableOrder: [ScannedFile] {
        let files = rows.map(\.file).filter { $0.status.isFlagged }
        let (column, ascending) = ScanRow.column(in: sortOrder) ?? (.name, true)
        return ScanList.sorted(files, column: column, ascending: ascending)
    }

    func exportCSV() {
        guard canExportCSV else { return }
        FlaggedCSVExporter.export(files: flaggedFilesInTableOrder, folderName: folder?.lastPathComponent ?? "")
        DebugLog.shared.record(.lifecycle, "Exported CSV")
    }

    func exportDebugLog() {
        let summary = settingsSummary
        DispatchQueue.global(qos: .userInitiated).async {
            let environment = DebugMachine.environment(settings: summary)
            DispatchQueue.main.async {
                let name = DebugLogDocument.fileName(appName: "CueFlux", at: Date())
                DebugLog.shared.record(.lifecycle, "Exporting debug log \(name)")
                let text = DebugLogDocument.document(
                    appName: "CueFlux",
                    environment: environment,
                    logText: DebugLog.shared.recentText(),
                    homeDirectory: DiagnosticsPaths.realHome()
                )
                DebugLogExporter.write(text: text, fileName: name)
            }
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
        scanCancel?.cancel()
        scanCancel = nil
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
        DiagnosticsActivityMemory.shared.set(diagnosticsActivity)
        noteTelemetryVolumes()
        if isOptimizing { runTally.noteRefresh() }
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
            if breadcrumbFile?.path == path { return }
            breadcrumbFile = (path: path, started: Date())
            DebugLog.shared.record(.queue, BreadcrumbText.fileBegan(name, number: numbering.displayIndex(total: optimizeTotal), total: optimizeTotal))
        case .optimized:
            closeBreadcrumbFile(path: path, name: name, outcome: "optimized", isError: false)
        case let .failed(failure):
            closeBreadcrumbFile(path: path, name: name, outcome: "failed (\(failure.tag))", isError: true)
        case .waiting, .verifying:
            break
        }
    }

    private func closeBreadcrumbFile(path: String, name: String, outcome: String, isError: Bool) {
        var seconds = 0.0
        if let file = breadcrumbFile, file.path == path {
            seconds = Date().timeIntervalSince(file.started)
            breadcrumbFile = nil
        }
        DebugLog.shared.record(.queue, BreadcrumbText.fileEnded(name, outcome: outcome, seconds: seconds), isError: isError)
    }

    /// Every 5 s while optimizing, on a utility queue, so a stuck main queue still gets a line.
    private func startHeartbeat() {
        let tally = runTally
        heartbeatPump.start { 
            tally.heartbeat(
                mainLag: LagReadout.shared.seconds(),
                memory: SystemTelemetry.shared.latestMemoryPhrase()
            )
        }
    }

    private func stopHeartbeat() {
        heartbeatPump.stop()
    }

    private func noteTelemetryVolumes() {
        let stamp = "\(folder?.path ?? "")|\(chosenFolderPath ?? "")|\(isOptimizing)|\(isScanning)"
        if stamp == telemetryVolumeStamp { return }
        telemetryVolumeStamp = stamp
        SystemTelemetry.shared.setTrackedVolumes(currentTelemetryVolumes())
    }

    /// Folder volume, the chosen originals volume, and each volume in an active run.
    private func currentTelemetryVolumes() -> [TelemetryVolumeRef] {
        var refs: [TelemetryVolumeRef] = []
        var seen = Set<String>()
        func add(_ url: URL) {
            let values = try? url.resourceValues(forKeys: [.volumeURLKey, .volumeNameKey])
            let root = (values?.volume ?? url).standardizedFileURL
            let path = root.path
            if seen.contains(path) { return }
            seen.insert(path)
            let named = values?.volumeName ?? ""
            let fallback = root.lastPathComponent
            let name = named.isEmpty ? (fallback.isEmpty ? path : fallback) : named
            refs.append(TelemetryVolumeRef(name: name, path: path))
        }
        if let folder { add(folder) }
        if let chosen = chosenFolderURL { add(chosen) }
        if isOptimizing {
            for row in rows {
                add(row.file.url)
            }
        }
        return refs
    }

    /// One line for the clean-exit marker.
    var diagnosticsActivity: String {
        if isOptimizing {
            return "optimizing \(numbering.displayIndex(total: optimizeTotal)) of \(optimizeTotal)\(isStopping ? ", stopping" : "")"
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

    private static func bookmarkData(for url: URL) -> Data? {
        try? url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    private var chosenFolderURL: URL? {
        if let scopedChosenFolder { return scopedChosenFolder }
        guard let path = chosenFolderRecord?.path, !path.isEmpty else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    /// Resolves the saved bookmark. A failure keeps the record. A stale bookmark is renewed and the path is updated.
    private func resolveChosenFolderBookmark() {
        guard let record = chosenFolderRecord, let data = record.bookmark else { return }
        var stale = false
        guard let resolved = try? URL(
            resolvingBookmarkData: data,
            options: [.withSecurityScope, .withoutUI, .withoutMounting],
            relativeTo: nil,
            bookmarkDataIsStale: &stale
        ) else {
            return
        }
        _ = resolved.startAccessingSecurityScopedResource()
        scopedChosenFolder = resolved
        guard stale else { return }
        let renewed = Self.bookmarkData(for: resolved) ?? data
        let updated = ChosenFolderRecord(path: resolved.path, bookmark: renewed)
        chosenFolderRecord = updated
        updated.save(to: defaults)
    }

    private func releaseChosenScope() {
        scopedChosenFolder?.stopAccessingSecurityScopedResource()
        scopedChosenFolder = nil
    }

    private static func volumeIsCaseSensitive(_ url: URL?) -> Bool {
        guard let url else { return false }
        let values = try? url.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey])
        return values?.volumeSupportsCaseSensitiveNames == true
    }

    private static func folderDisplayName(_ url: URL) -> String {
        let name = FileManager.default.displayName(atPath: url.path)
        if !name.isEmpty { return name }
        let component = url.lastPathComponent
        return component.isEmpty ? url.path : component
    }

    /// Nil when no chosen folder is saved or the folder is not on disk.
    private func anotherFolderDestinationSnapshot() -> AnotherFolderDestinationSnapshot? {
        guard let chosen = chosenFolderURL, Self.directoryExists(chosen.path) else { return nil }
        return AnotherFolderDestinationSnapshot(
            displayName: Self.folderDisplayName(chosen),
            driveDisplayName: VolumeCapacity.name(of: chosen),
            freeBytes: VolumeCapacity.freeBytes(at: chosen)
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
        let destination: AnotherFolderTarget?
        if originalsMode == .chosenFolder {
            guard case .ready = anotherFolderStatus else { return }
            guard let scanned = folder, let chosen = chosenFolderURL else { return }
            destination = AnotherFolderTarget(
                scannedRoot: scanned,
                chosenFolder: chosen,
                caseSensitive: Self.volumeIsCaseSensitive(chosen)
            )
            optimizeDestinationRoot = sheetContent.anotherFolder?.destinationRoot.map(Self.tildePath)
        } else {
            destination = nil
            optimizeDestinationRoot = nil
        }
        optimizeStop.reset()
        optimizeStopFlag = optimizeStop
        failureDetails = []
        optimizedPaths = []
        movedToTrash = false
        usedOriginals = false
        optimizeOriginals = originalsMode
        optimizedCount = 0
        numbering.beginRun()
        optimizeTotal = files.count
        outcome = nil
        isStopping = false
        quitAfterStop = false
        isOptimizing = true
        beginOptimizeActivity()
        optimizeFraction = 0
        optimizeFooter = OptimizeFooter.optimizing(1, of: files.count, name: files.first?.name ?? "")
        resetPendingRedraw()
        activities = OptimizeActivityMap.waiting(files.map(\.pathKey))
        publish()
        let runner = makeRunner()
        let originals = optimizeOriginals
        let tally = runTally
        tally.reset()
        breadcrumbFile = nil
        startHeartbeat()
        let firstPath = files.first?.url.path ?? ""
        let fileCount = files.count
        let originalsText = originals.summaryText
        let gate = runner.gate
        DispatchQueue.global(qos: .utility).async {
            let kind = gate.decision(for: firstPath).kind
            DebugLog.shared.record(.queue, BreadcrumbText.runBegan(files: fileCount, originals: originalsText, volume: kind.rawValue))
        }
        runner.run(files: files, originals: originals, destination: destination) { [weak self] event in
            if case .update(_, .optimizing) = event {
                tally.noteEmitted(isProgress: true)
            } else {
                tally.noteEmitted(isProgress: false)
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.apply(event)
                switch event {
                case .stopped, .finished:
                    self.completeOptimizeTask()
                case .update, .log:
                    break
                }
            }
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
            artifacts: mkcleanControl
        )
    }

    private func completeOptimizeTask() {
        endOptimizeActivity()
        noteStoppedIfNeeded()
        optimizeStopFlag = nil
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
        isStopping = false
        optimizeFraction = nil
    }

    @discardableResult
    private func presentQuitAlert() -> Bool {
        NSApp.activate(ignoringOtherApps: true)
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
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Quit")
        alert.buttons[1].keyEquivalent = "\u{1b}"
        alert.buttons[2].keyEquivalent = ""
        alert.window.identifier = NSUserInterfaceItemIdentifier("cueflux.quitAlert")
        alert.window.contentView?.setAccessibilityIdentifier("cueflux.quitAlert")
        alert.buttons[0].setAccessibilityIdentifier("cueflux.quitAlert.finish")
        alert.buttons[1].setAccessibilityIdentifier("cueflux.quitAlert.cancel")
        alert.buttons[2].setAccessibilityIdentifier("cueflux.quitAlert.quit")
        installQuitPeriodMonitor()
        alert.beginSheetModal(for: window) { [weak self] response in
            let index = response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
            self?.answerQuit(index)
        }
        return true
    }

    private func answerQuit(_ index: Int) {
        removeQuitKeyMonitor()
        switch index {
        case 0:
            finishCurrentFileThenQuit()
        case 1:
            cancelQuitPrompt()
        case 2:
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
        let identifier = "cueflux.mainWindow"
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
            DispatchQueue.main.async {
                self?.closeQuitSheetAsCancel()
            }
            return nil
        }
    }

    private func closeQuitSheetAsCancel() {
        guard quitPrompt != nil, let window = resolvedMainWindow(), let sheet = window.attachedSheet else { return }
        window.endSheet(sheet, returnCode: .alertSecondButtonReturn)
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
        runTally.noteApplied()
        let coalesce = Self.coalescedOptimizeRefresh(event)
        if coalesce {
            ordinaryProgressTick = true
        }
        defer {
            if coalesce {
                ordinaryProgressTick = false
            }
            preserveRowPaint = false
        }
        switch event {
        case let .update(path, activity):
            activities[nativePathKey(path)] = activity
            switch activity {
            case let .optimizing(progress):
                noteOptimizing(path: path, progress: progress)
            case .verifying:
                refreshOptimizeFooter()
            case .optimized:
                markOptimized(path)
            case let .failed(failure):
                failureDetails.append(failure.detail)
            case .waiting:
                break
            }
            noteBreadcrumb(path: path, activity: activity)
        case .log:
            break
        case let .stopped(optimized, total):
            clearTransientActivities()
            stopHeartbeat()
            DebugLog.shared.record(.queue, BreadcrumbText.runStopped(optimized: optimized, total: total))
            optimizeFooter = OptimizeFooter.stopped(optimized: optimized, of: total)
            isOptimizing = false
            isStopping = false
            optimizeFraction = nil
        case let .finished(optimized, failed, total, trash, originals):
            resetPendingRedraw()
            stopHeartbeat()
            DebugLog.shared.record(.queue, BreadcrumbText.runFinished(optimized: optimized, failed: failed, total: total))
            movedToTrash = trash
            usedOriginals = originals
            optimizeFooter = nil
            isOptimizing = false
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
                        replaced: optimizeOriginals == .replace
                    ),
                    singleLineDetail: optimizeOriginals == .chosenFolder && optimizeDestinationRoot != nil
                )
            }
        }
        publish()
    }

    /// Progress and verify ticks stay coalesced through `publish()`. Finished and failed rows do not.
    private static func coalescedOptimizeRefresh(_ event: OptimizeEvent) -> Bool {
        guard case let .update(_, activity) = event else { return false }
        return ActivityRefreshPlanning.coalesces(activity)
    }

    private func noteOptimizing(path: String, progress: OptimizeProgress?) {
        numbering.noteFile(path: path)
        let completed = numbering.completed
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
        if !optimizedPaths.contains(path) {
            optimizedPaths.append(path)
        }
        if let index = rows.firstIndex(where: { $0.file.pathKey == key }) {
            var file = rows[index].file
            file.status = .front
            rows[index] = ScanRow(file: file)
        }
    }

    private func clearTransientActivities() {
        var next = activities
        var changed = false
        for (path, activity) in activities {
            switch activity {
            case .waiting, .optimizing, .verifying:
                next[path] = nil
                changed = true
            case .optimized, .failed:
                break
            }
        }
        if changed {
            activities = next
        }
        resetPendingRedraw()
    }

    private func optimizeRunName() -> String {
        if let currentFilePath = numbering.currentPath, let name = rows.first(where: { $0.file.pathKey == nativePathKey(currentFilePath) })?.file.name {
            return name
        }
        return rows.first?.file.name ?? "the file"
    }

    private func refreshOptimizeFooter() {
        let name = optimizeRunName()
        if isStopping {
            optimizeFooter = OptimizeFooter.finishing(name, optimized: optimizedCount, of: optimizeTotal)
        } else {
            let current = numbering.displayIndex(total: optimizeTotal)
            optimizeFooter = OptimizeFooter.optimizing(current, of: optimizeTotal, name: name)
        }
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
    var singleLineDetail: Bool = false
}

private struct UnavailableMkclean: MkcleanRunning {
    func run(
        input: URL,
        output: URL,
        onProgress: @escaping @Sendable (OptimizeProgress) -> Void
    ) throws -> MkcleanRunResult {
        _ = input
        _ = output
        _ = onProgress
        return MkcleanRunResult(status: 1, arguments: MkcleanInvocation.arguments(inputPath: input.path, outputPath: output.path))
    }
}
