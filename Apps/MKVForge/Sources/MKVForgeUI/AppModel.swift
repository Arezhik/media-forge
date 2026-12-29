import AppKit
import Combine
import Foundation
import SwiftUI
import UserNotifications
import MKVForgeCore
import MediaCore
import MediaUI

// The app's state and actions (docs/design/v1-layout-contract_v2.md, v2.1 addendum).
// The rules live in MKVForgeCore (ModeState, Workflow, QuitFlow, StatusLines, …), which
// `swift test` checks on Linux; this class only feeds them and talks to AppKit. Rules:
// - Each mode keeps its own folders, scan, checkboxes and last summary.
// - Scans and batches run off the main thread. Their updates come back through an
//   AsyncStream pumped by one main-actor task, so they arrive in order.
// - Esc stops a scan (task cancel, rows untouched) or cancels a batch. ⌥Esc and ⌥⌘.
//   use the other Cancel behavior. Option is a `flagsChanged` monitor.
// - Quitting never holds `.terminateLater` across a file (v2.1 §1.4).
// - Menus read `CommandState`, which publishes only when a flag changes (L9, L11).

/// Undo target for Remux match picks. The window's undo manager retains it per action
/// and calls back on the main thread; the model hop uses `MainActor.assumeIsolated`.
private final class MatchUndoHub: NSObject {
    nonisolated(unsafe) weak var model: AppModel?

    @objc func undoMatch(_ token: Any?) {
        let text = token as? String ?? ""
        let picks = MatchPickCodec.decode(text)
        let model = self.model
        MainActor.assumeIsolated {
            model?.restoreMatchPicks(picks)
        }
    }
}

private enum MatchPickCodec {
    static func encode(_ picks: [RemuxPick]) -> String {
        guard let data = try? JSONEncoder().encode(picks),
              let text = String(data: data, encoding: .utf8) else { return "[]" }
        return text
    }

    static func decode(_ text: String) -> [RemuxPick] {
        guard let data = text.data(using: .utf8),
              let picks = try? JSONDecoder().decode([RemuxPick].self, from: data) else { return [] }
        return picks
    }
}

/// What the menus read. Published only when a value changes (L9).
@MainActor
public final class CommandState: ObservableObject {
    @Published public private(set) var flags = CommandFlags()

    func update(_ new: CommandFlags) {
        if new != flags { flags = new }
    }
}

@MainActor
public final class AppModel: ObservableObject {
    @Published private(set) var toolStatus: ToolStatus = .checking { didSet { refreshCommands() } }
    @Published private(set) var activeMode: ScanMode = .split { didSet { refreshCommands() } }
    /// Counts mode switches. Not published: it only changes together with `activeMode`. The
    /// window uses it to clear the table selection in the same update as the switch.
    private(set) var modeSwitchCount = 0
    @Published private(set) var split = ModeState(mode: .split) { didSet { refreshCommands() } }
    @Published private(set) var remux = ModeState(mode: .remux) { didSet { refreshCommands() } }
    @Published private(set) var workflow = Workflow() { didSet { refreshCommands() } }
    /// A scan that failed (a folder can't be read), shown in the Scan row caption.
    @Published private(set) var scanErrors: [ScanMode: String] = [:]
    @Published private(set) var settings = AppSettings()
    /// True while Option is held. The toolbar Cancel title follows this live.
    @Published private(set) var optionHeld = false { didSet { refreshCommands() } }
    /// True when notifications are off or unavailable for MKVForge (Settings shows a note).
    @Published private(set) var notificationsBlocked = false

    public let commands = CommandState()
    private(set) weak var mainWindow: NSWindow?
    private let defaults: UserDefaults

    private var scanTask: Task<Void, Never>?
    private var runTask: Task<Void, Never>?
    private var runner: BatchRunner?
    /// This session's recent Split outputs: a Remux scan doesn't flag them as still
    /// changing (L32). Memory only.
    private var freshOutputs = FreshOutputs()
    private var toolCheck = 0
    private var escapeMonitor: Any?
    private var optionMonitor: Any?
    /// Set once MKVForge has decided to quit; no more alerts or batch-end feedback.
    private var terminating = false
    /// `applicationShouldTerminate` returned `.terminateLater` and still needs a reply.
    private var awaitingTerminateReply = false
    /// Undo target for Choose Match / Unmatch. The window's undo manager retains it.
    private let matchUndo = MatchUndoHub()

    public init(defaults: UserDefaults = UITestingLaunch.defaults) {
        self.defaults = defaults
        matchUndo.model = self
        DebugLog.shared.configure(
            appName: AppIdentity.name,
            directory: DebugLog.libraryLogsDirectory(appName: AppIdentity.name),
            mirror: { AppLog.write($0) }
        )
        let loaded = AppSettings.load(from: defaults)
        settings = loaded.settings
        activeMode = loaded.settings.activeMode
        split = ModeState(mode: .split, folders: loaded.settings.folders[.split] ?? [:])
        remux = ModeState(mode: .remux, folders: loaded.settings.folders[.remux] ?? [:])
        logLaunch()
        detectTool()
        installKeyMonitors()
        refreshNotificationStatus()
        refreshCommands()
        applyUITestingFolders()
    }

    /// Main-actor cleanup. A nonisolated `deinit` cannot read these non-Sendable tokens.
    isolated deinit {
        removeKeyMonitors()
    }

    // MARK: Derived state

    var current: ModeState { state(for: activeMode) }
    var toolUsable: Bool { toolStatus.isUsable }

    /// True while a scan, split, or remux is still running.
    public var isJobRunning: Bool {
        workflow.activity.isScanning || workflow.activity.isBusy
    }

    /// State line under the app name in the host tool header.
    public var embeddedHeaderSubtitle: String {
        StatusLines.subtitle(workflow, current, toolUsable: toolUsable)
    }
    var enablement: Enablement { workflow.enablement(current, toolUsable: toolUsable) }

    /// The Match on MKA Name switch is off while a Remux scan or Remux batch is in progress.
    var remuxMatchLocked: Bool {
        let working: ScanMode?
        if workflow.activity.isBatch {
            working = workflow.batch?.mode
        } else if workflow.activity.isScanning {
            working = activeMode
        } else {
            working = nil
        }
        return RemuxMatchLock.isLocked(activity: workflow.activity, workingMode: working)
    }

    /// Scan child folders applies to both modes, so the switch is off during any scan or batch.
    var scanChildFoldersLocked: Bool {
        ScanChildFoldersLock.isLocked(activity: workflow.activity)
    }

    /// Two files at a time is off during any scan or batch. Changing it does not clear the queue.
    var twoFilesAtATimeLocked: Bool {
        TwoFilesAtATimeLock.isLocked(activity: workflow.activity)
    }

    /// Set after a pick so the queue selects that pair and focuses its checkbox. Cleared by the view.
    @Published private(set) var matchFocusRowID: String?

    func state(for mode: ScanMode) -> ModeState {
        mode == .split ? split : remux
    }

    private func mutate(_ mode: ScanMode, _ change: (inout ModeState) -> Void) {
        switch mode {
        case .split: change(&split)
        case .remux: change(&remux)
        }
    }

    /// What this click will do. Option inverts the Settings switch for that click only.
    var cancelIntent: CancelIntent {
        CancelIntent.resolve(cancelStopsImmediately: settings.cancelStopsImmediately, optionHeld: optionHeld)
    }

    private func refreshCommands() {
        commands.update(workflow.commandFlags(
            state(for: activeMode),
            toolUsable: toolStatus.isUsable,
            cancelTitle: cancelIntent.buttonLabel
        ))
    }

    /// The Scan row caption for the active mode.
    var scanCaption: String {
        if case let .scanning(progress) = workflow.activity { return ScanCaption.scanning(progress) }
        if let error = scanErrors[activeMode] { return error }
        return ScanCaption.idle(current, toolUsable: toolUsable)
    }

    var scanFailed: Bool { !workflow.activity.isScanning && scanErrors[activeMode] != nil }

    // MARK: Mode and folders

    public func selectMode(_ mode: ScanMode) {
        guard mode != activeMode, enablement.modeSwitch else { return }
        modeSwitchCount += 1
        activeMode = mode
        settings.activeMode = mode
        settings.save(to: defaults)
        DebugLog.shared.record(.queue, "Mode \(mode.displayName)")
    }

    /// Choose… : an open panel as a sheet, starting at the remembered folder.
    func chooseFolder(_ role: FolderRole) {
        guard enablement.chooseFolders else { return }
        let mode = activeMode
        let directory = state(for: mode).folder(role).map { URL(fileURLWithPath: $0, isDirectory: true) }
        FilePanels.chooseFolder(
            message: "Choose the \(role.displayName) folder (\(FolderDisplay.holds(role, mode: mode))).",
            prompt: "Choose",
            canCreateDirectories: role == .output,
            directoryURL: directory,
            attachedTo: mainWindow
        ) { [weak self] url in
            guard let url else { return }
            self?.setFolder(url.path, role: role, mode: mode)
        }
    }

    private func setFolder(_ path: String, role: FolderRole, mode: ScanMode) {
        guard !workflow.activity.isBusy else { return }
        let hadScan = state(for: mode).scan != nil
        mutate(mode) { $0.setFolder(path, for: role) }
        if mode == .remux && hadScan && state(for: mode).scan == nil { clearMatchUndo() }
        scanErrors[mode] = nil
        settings.setFolder(path, mode, role)
        settings.save(to: defaults)
        DebugLog.shared.record(.queue, "Chose the \(mode.displayName) \(role.displayName) folder")
    }

    /// `--uitesting` only. Seed folders from `UITEST_*` as if they were chosen
    /// in the Choose… panels. Does not start a scan, and does not write
    /// security-scoped bookmarks.
    private func applyUITestingFolders() {
        let seed = UITestingLaunch.folderSeed()
        guard !seed.isEmpty else { return }
        if let path = seed[.source] { setFolder(path, role: .source, mode: .split) }
        if let path = seed[.output] {
            setFolder(path, role: .output, mode: .split)
            setFolder(path, role: .output, mode: .remux)
        }
        if let path = seed[.video] { setFolder(path, role: .video, mode: .remux) }
        if let path = seed[.audio] { setFolder(path, role: .audio, mode: .remux) }
    }

    // MARK: Scan (G2)

    public func scan() {
        let mode = activeMode
        let modeState = state(for: mode)
        guard let tool = toolStatus.executable, workflow.enablement(modeState, toolUsable: true).scan else { return }
        guard workflow.startScan() else { return }
        scanErrors[mode] = nil
        let roles = ModeState.roles(for: mode)
        let folders = roles.compactMap { modeState.folder($0) }
        guard folders.count == roles.count else {
            workflow.scanEnded()
            return
        }
        DebugLog.shared.record(.queue, "Scan \(mode.displayName) started")
        announce(ScanCaption.startedAnnouncement)
        let scanner = FolderScanner(identifier: MKVMergeIdentifier(executable: tool))
        freshOutputs.prune(now: Date())
        let fresh = freshOutputs
        let matchOnMKAName = settings.matchOnMKAName
        let scanChildFolders = settings.scanChildFolders
        let (progress, progressInput) = AsyncStream<ScanProgress>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let pump = Task { [weak self] in
            for await update in progress {
                self?.workflow.scanProgress(update)
            }
        }
        scanTask = Task { [weak self] in
            let report: @Sendable (ScanProgress) -> Void = { progressInput.yield($0) }
            do {
                let result: ScanResult
                switch mode {
                case .split:
                    result = try await scanner.scanSplit(source: folders[0], output: folders[1], scanChildFolders: scanChildFolders, progress: report)
                case .remux:
                    result = try await scanner.scanRemux(video: folders[0], audio: folders[1], output: folders[2], fresh: fresh, matchOnMKAName: matchOnMKAName, scanChildFolders: scanChildFolders, progress: report)
                }
                progressInput.finish()
                pump.cancel()
                self?.scanFinished(result, mode: mode)
            } catch is CancellationError {
                progressInput.finish()
                pump.cancel()
                self?.scanStopped(mode: mode)
            } catch {
                progressInput.finish()
                pump.cancel()
                self?.scanFailed(error, mode: mode)
            }
        }
    }

    /// Esc or Stop Scan: the old rows come back exactly as they were.
    public func stopScan() {
        guard workflow.activity.isScanning else { return }
        DebugLog.shared.record(.queue, "Scan stop requested")
        scanTask?.cancel()
    }

    private func scanFinished(_ result: ScanResult, mode: ScanMode) {
        scanTask = nil
        // One assignment: the new rows replace the old ones in one step (v2.1 §2.4).
        mutate(mode) { $0.applyScan(result) }
        if mode == .remux { clearMatchUndo() }
        workflow.scanEnded()
        DebugLog.shared.record(.queue, "Scan \(mode.displayName) finished: \(result.nameCount) names, \(result.readyCount) ready, \(result.flaggedCount) flagged")
        announce(ScanCaption.finishedAnnouncement(result))
    }

    private func scanStopped(mode: ScanMode) {
        scanTask = nil
        workflow.scanEnded()
        DebugLog.shared.record(.queue, "Scan \(mode.displayName) stopped")
        announce(ScanCaption.stoppedAnnouncement)
    }

    private func scanFailed(_ error: Error, mode: ScanMode) {
        scanTask = nil
        workflow.scanEnded()
        scanErrors[mode] = ScanCaption.failed(error)
        DebugLog.shared.record(.error, "Scan \(mode.displayName) failed", isError: true)
    }

    // MARK: Checkboxes

    func setChecked(_ id: String, _ checked: Bool) {
        guard enablement.checkboxes else { return }
        mutate(activeMode) { _ = $0.setChecked(id, checked) }
    }

    func toggle(_ ids: Set<String>) {
        guard enablement.checkboxes, !ids.isEmpty else { return }
        mutate(activeMode) { $0.toggle(ids) }
    }

    public func selectAllReady() {
        guard enablement.selectAll else { return }
        mutate(activeMode) { $0.selectAllReady() }
    }

    public func deselectAll() {
        guard enablement.selectAll else { return }
        mutate(activeMode) { $0.deselectAll() }
    }

    // MARK: Batch

    /// The toolbar's primary slot.
    func primaryAction() {
        switch workflow.activity {
        case .idle: startRun()
        case .running: cancelBatch()
        case .scanning, .cancelling: break
        }
    }

    public func startRun() {
        let mode = activeMode
        let modeState = state(for: mode)
        guard let tool = toolStatus.executable, workflow.enablement(modeState, toolUsable: true).primary, !workflow.activity.isBusy else { return }
        let jobs = modeState.jobs()
        guard workflow.startRun(mode: mode, total: jobs.count) else { return }
        mutate(mode) { $0.beginRun(jobs) }
        let flagged = modeState.flaggedCount
        let twoFilesAtATime = settings.twoFilesAtATime
        let runner = BatchRunner(executable: tool)
        self.runner = runner
        if settings.notifyWhenFinished { requestNotificationAuthorizationIfNeeded() }
        let (events, eventInput) = AsyncStream<RunEvent>.makeStream()
        let pump = Task { [weak self] in
            for await event in events {
                self?.handle(event, mode: mode)
            }
        }
        runTask = Task {
            await runner.run(jobs, flaggedCount: flagged, twoFilesAtATime: twoFilesAtATime, onEvent: { eventInput.yield($0) })
            eventInput.finish()
            // The batch is over only when every event has been shown.
            await pump.value
        }
    }

    /// Cancel. The Settings switch and Option choose finish-current or an immediate stop.
    /// A second click while a cancel is already in progress does nothing.
    @discardableResult
    public func cancelBatch(optionHeld explicit: Bool? = nil) -> Bool {
        let held = explicit ?? (optionHeld || NSEvent.modifierFlags.contains(.option))
        let intent = CancelIntent.resolve(cancelStopsImmediately: settings.cancelStopsImmediately, optionHeld: held)
        let immediate = intent.behavior == .immediate
        guard workflow.cancel(immediate: immediate) else { return false }
        if immediate {
            // Same kill as Quit, after the Ready flag, and without quitting.
            killCurrentWork(returnToReady: true)
            if let name = workflow.batch?.currentName, !name.isEmpty {
                announce(CancelIntent.stoppingAnnouncement(fileName: name))
            }
            DebugLog.shared.record(.queue, "Immediate cancel requested")
        } else {
            runner?.requestStop()
            DebugLog.shared.record(.queue, "Cancel requested")
        }
        mutate(workflow.batch?.mode ?? activeMode) { $0.markCancelling() }
        return true
    }

    private func handle(_ event: RunEvent, mode: ScanMode) {
        if case .progress = event {
            workflow.apply(event)
            return
        }
        mutate(mode) { $0.apply(event) }
        guard case let .batchFinished(summary) = event else {
            workflow.apply(event)
            return
        }
        runner = nil
        runTask = nil
        if mode == .split {
            freshOutputs.prune(now: Date())
            freshOutputs.record(paths: summary.outputPaths, at: Date())
        }
        let action = workflow.batchEnded(
            summary,
            appIsActive: NSApp.isActive,
            notifyOn: settings.notifyWhenFinished,
            bounceOn: settings.bounceWhenFinished
        )
        switch action {
        case .quitQuietly:
            DebugLog.shared.record(.lifecycle, "Batch stopped; quitting (Finish Current File)")
            finishTerminating()
        case let .feedback(feedback):
            guard !terminating else { return }
            deliver(feedback)
        }
    }

    // MARK: Show in Finder (L7)

    /// Bottom bar: this run's outputs, or the Output folder.
    func showOutputsInFinder() {
        let modeState = current
        guard let summary = modeState.lastSummary, let output = modeState.folder(.output) else { return }
        reveal(RevealPlan.plan(outputFolder: output, outputs: summary.outputPaths, exists: Self.exists))
    }

    /// A folder field or a Done row.
    func reveal(path: String) {
        reveal(RevealPlan.plan(item: path, exists: Self.exists))
    }

    /// `activateFileViewerSelecting` stretches the Finder window to the desktop (#31).
    private static let selectFileAPI = "NSWorkspace.selectFile(_:inFileViewerRootedAtPath:)"

    private func reveal(_ plan: RevealPlan) {
        switch plan {
        case let .select(paths) where paths.count == 1:
            let path = paths[0]
            // An empty root selects the file in the main viewer. A parent folder opens a new one.
            Reveal.selectFile(path: path)
            DebugLog.shared.record(.lifecycle, "Show in Finder: 1 item(s) api=\(Self.selectFileAPI)")
        case let .select(paths):
            // Several files: open their folder with no selection. Selecting them stretches Finder.
            guard let folder = Self.sharedParentFolder(paths) else { return }
            revealFolder(folder)
        case let .folder(path):
            revealFolder(path)
        case let .nothing(reason):
            DebugLog.shared.record(.lifecycle, "Show in Finder: nothing to show (\(reason))", isWarning: true)
            // A clear message when the file is gone (L7).
            let alert = NSAlert()
            alert.alertStyle = .informational
            alert.messageText = "Nothing to show in Finder"
            alert.informativeText = reason
            alert.addButton(withTitle: "OK")
            if let window = mainWindow, window.attachedSheet == nil {
                alert.beginSheetModal(for: window, completionHandler: nil)
            } else {
                alert.runModal()
            }
        }
    }

    private func revealFolder(_ path: String) {
        Reveal.selectFolder(path: path)
        DebugLog.shared.record(.lifecycle, "Show in Finder: Output folder api=\(Self.selectFileAPI)")
    }

    /// Parent directory shared by every path. Multi-file Show in Finder opens that folder.
    private static func sharedParentFolder(_ paths: [String]) -> String? {
        let parents = paths.map {
            URL(fileURLWithPath: ($0 as NSString).deletingLastPathComponent).standardizedFileURL.path
        }
        guard let folder = parents.first, !folder.isEmpty, parents.allSatisfy({ $0 == folder }) else { return nil }
        return folder
    }

    private static func exists(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: path)
    }

    // MARK: mkvmerge (v2 §8, §9; L15)

    /// Looks for mkvmerge off the main thread. Runs at launch, when the app becomes
    /// active, and after a Settings change.
    public func detectTool() {
        toolCheck += 1
        let check = toolCheck
        let chosen = settings.chosenToolPath
        Task {
            let status = await Task.detached(priority: .utility) {
                ToolStatus.resolve(chosen: chosen)
            }.value
            guard check == self.toolCheck else { return }
            if status != self.toolStatus { self.toolStatus = status }
        }
    }

    /// Choose mkvmerge… (banner) and Choose… (Settings): the MKVToolNix app or the binary.
    func chooseTool() {
        FilePanels.chooseTool(
            message: "Choose the MKVToolNix app or the mkvmerge program.",
            prompt: "Choose",
            canChooseDirectories: false,
            treatsFilePackagesAsDirectories: false,
            directoryURL: URL(fileURLWithPath: "/Applications", isDirectory: true),
            attachedTo: NSApp.keyWindow
        ) { [weak self] url in
            guard let url else { return }
            self?.setChosenTool(url.path)
        }
    }

    private func setChosenTool(_ path: String?) {
        settings.chosenToolPath = path
        settings.save(to: defaults)
        DebugLog.shared.record(.tool, path == nil ? "mkvmerge: back to the automatic search" : "mkvmerge: a copy was chosen in Settings")
        toolStatus = .checking
        detectTool()
    }

    func useAutomaticTool() {
        setChosenTool(nil)
    }

    // MARK: Batch end feedback (v2 §7)

    func setNotify(_ on: Bool) {
        guard on != settings.notifyWhenFinished else { return }
        settings.notifyWhenFinished = on
        settings.save(to: defaults)
        DebugLog.shared.record(.lifecycle, "Notification when finished \(on ? "on" : "off")")
        refreshNotificationStatus()
    }

    func setBounce(_ on: Bool) {
        guard on != settings.bounceWhenFinished else { return }
        settings.bounceWhenFinished = on
        settings.save(to: defaults)
        DebugLog.shared.record(.lifecycle, "Dock bounce when finished \(on ? "on" : "off")")
    }

    /// Match on MKA Name (v2.2 §A). Changing it drops the Remux queue back to not scanned.
    func setMatchOnMKAName(_ on: Bool) {
        guard !remuxMatchLocked, on != settings.matchOnMKAName else { return }
        settings.matchOnMKAName = on
        settings.save(to: .standard)
        mutate(.remux) { $0.matchSettingChanged() }
        scanErrors[.remux] = nil
        clearMatchUndo()
        DebugLog.shared.record(.lifecycle, "Match on MKA Name \(on ? "on" : "off")")
        if activeMode == .remux { announce(MatchOnMKAName.clearedAnnouncement) }
    }

    /// Scan child folders (v2.5). Changing it drops both queues. Remux picks go with the Remux queue.
    func setScanChildFolders(_ on: Bool) {
        guard !scanChildFoldersLocked, on != settings.scanChildFolders else { return }
        settings.scanChildFolders = on
        settings.save(to: defaults)
        mutate(.split) { $0.childFolderSettingChanged() }
        mutate(.remux) { $0.childFolderSettingChanged() }
        scanErrors[.split] = nil
        scanErrors[.remux] = nil
        clearMatchUndo()
        DebugLog.shared.record(.lifecycle, "Scan child folders \(on ? "on" : "off")")
        announce(ScanChildFolders.clearedAnnouncement)
    }

    /// Cancel stops the current file immediately. A change applies to the next Cancel only.
    func setCancelStopsImmediately(_ on: Bool) {
        guard on != settings.cancelStopsImmediately else { return }
        settings.cancelStopsImmediately = on
        settings.save(to: defaults)
        DebugLog.shared.record(.lifecycle, "Cancel stops immediately \(on ? "on" : "off")")
        refreshCommands()
    }

    /// Experimental. On muxes two files at once. Does not clear the queue.
    /// Locked while a scan or a batch is running.
    func setTwoFilesAtATime(_ on: Bool) {
        guard !twoFilesAtATimeLocked, on != settings.twoFilesAtATime else { return }
        settings.twoFilesAtATime = on
        settings.save(to: defaults)
        DebugLog.shared.record(.lifecycle, "Two files at a time \(on ? "on" : "off")")
    }

    // MARK: Choose Match (v2.2 §B)

    func clearMatchFocus() { matchFocusRowID = nil }

    /// Pairs an Ambiguous match row with one candidate. One undo step named Match.
    func chooseMatch(rowID: String, candidatePath: String) {
        guard activeMode == .remux, enablement.checkboxes else { return }
        guard let row = remux.row(rowID), let menu = row.item.matchMenu else { return }
        guard menu.candidates.contains(where: { $0.path == candidatePath }) else { return }
        let pick: RemuxPick
        switch menu.side {
        case .audio:
            guard let audioPath = row.item.mkaPath else { return }
            pick = RemuxPick(audioPath: audioPath, videoPath: candidatePath)
        case .video:
            guard let videoPath = row.item.sourcePath else { return }
            pick = RemuxPick(audioPath: candidatePath, videoPath: videoPath)
        }
        let previous = remux.picks
        registerMatchUndo(picks: previous)
        let focus = applyPicks(previous + [pick])
        DebugLog.shared.record(.queue, "Remux match choice changed")
        guard let focus else { return }
        matchFocusRowID = focus
        let audio = (pick.audioPath as NSString).lastPathComponent
        let video = (pick.videoPath as NSString).lastPathComponent
        announce(MatchOnMKAName.pairedAnnouncement(audioFileName: audio, videoFileName: video))
    }

    /// Splits a pair the user picked and scores the group again. One undo step named Match.
    func unmatch(rowID: String) {
        guard activeMode == .remux, enablement.checkboxes else { return }
        guard let row = remux.row(rowID), row.item.matchedByYou,
              let audio = row.item.mkaPath, let video = row.item.sourcePath else { return }
        let previous = remux.picks
        registerMatchUndo(picks: previous)
        _ = applyPicks(previous.filter { $0 != RemuxPick(audioPath: audio, videoPath: video) })
        DebugLog.shared.record(.queue, "Remux match choice changed")
    }

    /// Undo or redo of a match. Registers the inverse on the same undo stack.
    func restoreMatchPicks(_ picks: [RemuxPick]) {
        guard !workflow.activity.isBusy else { return }
        let current = remux.picks
        registerMatchUndo(picks: current)
        if let focus = applyPicks(picks) { matchFocusRowID = focus }
    }

    private func applyPicks(_ picks: [RemuxPick]) -> String? {
        var focus: String?
        mutate(.remux) { focus = $0.applyMatchPicks(picks) }
        return focus
    }

    private func registerMatchUndo(picks: [RemuxPick]) {
        guard let undo = mainWindow?.undoManager else { return }
        undo.registerUndo(withTarget: matchUndo, selector: #selector(MatchUndoHub.undoMatch(_:)), object: MatchPickCodec.encode(picks))
        undo.setActionName("Match")
    }

    private func clearMatchUndo() {
        mainWindow?.undoManager?.removeAllActions(withTarget: matchUndo)
    }

    /// Nil without a bundle ID: UNUserNotificationCenter would crash (plan §3.3).
    private var notificationCenter: UNUserNotificationCenter? {
        Bundle.main.bundleIdentifier == nil ? nil : UNUserNotificationCenter.current()
    }

    public func refreshNotificationStatus() {
        guard let center = notificationCenter else {
            notificationsBlocked = true
            return
        }
        center.getNotificationSettings { [weak self] notificationSettings in
            let status = notificationSettings.authorizationStatus
            Task { @MainActor in
                self?.notificationsBlocked = status == .denied
            }
        }
    }

    /// Asked lazily, at the first batch start with the switch on (a person is there).
    private func requestNotificationAuthorizationIfNeeded() {
        guard notificationCenter != nil else {
            DebugLog.shared.record(.lifecycle, "Notifications unavailable (no bundle identifier)", isWarning: true)
            notificationsBlocked = true
            return
        }
        UNUserNotificationCenter.current().getNotificationSettings { [weak self] notificationSettings in
            let status = notificationSettings.authorizationStatus
            Task { @MainActor in
                guard status == .notDetermined else { return }
                await self?.completeNotificationAuthorization()
            }
        }
    }

    /// Runs on the main actor so the non-Sendable notification center is not captured by a callback.
    private func completeNotificationAuthorization() async {
        let granted: Bool
        do {
            granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        } catch {
            let detail = " (\(error.localizedDescription))"
            DebugLog.shared.record(.lifecycle, "Notification permission not granted\(detail)", isWarning: true)
            notificationsBlocked = true
            return
        }
        DebugLog.shared.record(
            .lifecycle,
            "Notification permission \(granted ? "granted" : "not granted")",
            isWarning: !granted
        )
        notificationsBlocked = !granted
    }

    private func deliver(_ feedback: BatchEndFeedback) {
        if feedback.bounce {
            _ = NSApp.requestUserAttention(.informationalRequest)
            DebugLog.shared.record(.lifecycle, "Dock bounce")
        }
        guard feedback.notify else { return }
        guard notificationCenter != nil else {
            DebugLog.shared.record(.lifecycle, "Notification skipped: no bundle identifier", isWarning: true)
            notificationsBlocked = true
            return
        }
        let title = feedback.title
        let body = feedback.body
        UNUserNotificationCenter.current().getNotificationSettings { [weak self] notificationSettings in
            let status = notificationSettings.authorizationStatus
            Task { @MainActor in
                guard status == .authorized || status == .provisional else {
                    DebugLog.shared.record(.lifecycle, "Notification skipped: not allowed for MKVForge", isWarning: true)
                    self?.notificationsBlocked = true
                    return
                }
                let content = UNMutableNotificationContent()
                content.title = title
                content.body = body
                let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
                do {
                    try await UNUserNotificationCenter.current().add(request)
                    DebugLog.shared.record(.lifecycle, "Notification sent")
                } catch {
                    DebugLog.shared.record(.lifecycle, "Notification failed: \(error.localizedDescription)", isWarning: true)
                }
            }
        }
    }

    func openNotificationSettings() {
        let id = Bundle.main.bundleIdentifier ?? "com.arezhik.MKVForge"
        let candidates = [
            "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(id)",
            "x-apple.systempreferences:com.apple.preference.notifications",
        ]
        for text in candidates {
            if let url = URL(string: text), NSWorkspace.shared.open(url) { return }
        }
        DebugLog.shared.record(.lifecycle, "Couldn't open System Settings > Notifications", isWarning: true)
    }

    // MARK: Esc and Option (v2 §11, v2.1 §2.3, issue #57)

    /// Both monitors. Termination and `isolated deinit` share this so neither token leaks.
    private func removeKeyMonitors() {
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        if let optionMonitor { NSEvent.removeMonitor(optionMonitor) }
        escapeMonitor = nil
        optionMonitor = nil
    }

    /// Local monitors. Esc and ⌥⌘. need the main window key. Option relabels Cancel
    /// wherever focus is, including Settings. Removed on the main actor.
    private func installKeyMonitors() {
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let handled = MainActor.assumeIsolated { self?.handleKeyDown(event) ?? false }
            return handled ? nil : event
        }
        optionMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            let held = event.modifierFlags.contains(.option)
            MainActor.assumeIsolated { self?.setOptionHeld(held) }
            return event
        }
    }

    private func setOptionHeld(_ held: Bool) {
        guard held != optionHeld else { return }
        optionHeld = held
    }

    /// Escape is 53. Period is 47. Plain ⌘. stays on the Batch menu item.
    private func handleKeyDown(_ event: NSEvent) -> Bool {
        guard let window = mainWindow, NSApp.keyWindow === window, window.attachedSheet == nil else { return false }
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            .subtracting([.function, .numericPad, .capsLock])
        switch event.keyCode {
        case 53:
            if modifiers.isEmpty { return handleCancelKey(optionHeld: false) }
            if modifiers == .option { return handleCancelKey(optionHeld: true) }
            return false
        case 47 where modifiers == [.command, .option]:
            return handleCancelKey(optionHeld: true)
        default:
            return false
        }
    }

    /// Plain Esc also stops a scan. Option never does: ⌥Esc is Force Cancel only.
    private func handleCancelKey(optionHeld: Bool) -> Bool {
        switch workflow.activity {
        case .scanning:
            guard !optionHeld else { return false }
            stopScan()
            return true
        case .running:
            return cancelBatch(optionHeld: optionHeld)
        case .idle, .cancelling:
            return false
        }
    }

    // MARK: Window and quitting (G1, v2.1 §1)

    func attachMainWindow(_ window: NSWindow) {
        guard mainWindow !== window else { return }
        mainWindow = window
        DebugLog.shared.record(.window, "Main window ready")
    }

    /// The window's close button and ⌘W.
    func mainWindowShouldClose() -> Bool {
        guard !terminating else { return true }
        switch QuitFlow.decide(workflow) {
        case .quitNow:
            return true
        case let .ask(alert):
            presentQuitAlert(alert, fromTerminate: false)
            return false
        }
    }

    /// Closing the single window quits, even with Settings open (v2.1 §1.6).
    func mainWindowWillClose() {
        guard !terminating else { return }
        terminating = true
        scanTask?.cancel()
        DebugLog.shared.record(.lifecycle, "Main window closed; quitting")
        DispatchQueue.main.async {
            NSApp.terminate(nil)
        }
    }

    /// ⌘Q, the Dock's Quit, logout and shutdown.
    public func shouldTerminate() -> NSApplication.TerminateReply {
        if terminating { return .terminateNow }
        switch QuitFlow.decide(workflow) {
        case .quitNow:
            terminating = true
            scanTask?.cancel()
            return .terminateNow
        case let .ask(alert):
            if presentQuitAlert(alert, fromTerminate: true) {
                awaitingTerminateReply = true
                return .terminateLater
            }
            return .terminateCancel
        }
    }

    /// Shows the G1 sheet on the main window. False when it can't be shown.
    @discardableResult
    private func presentQuitAlert(_ quitAlert: QuitAlert, fromTerminate: Bool) -> Bool {
        guard let window = mainWindow else { return false }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        guard window.attachedSheet == nil else { return false }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = quitAlert.title
        alert.informativeText = quitAlert.message
        for title in quitAlert.buttons {
            alert.addButton(withTitle: title)
        }
        if alert.buttons.count == 3 {
            alert.buttons[1].hasDestructiveAction = true
            alert.buttons[1].keyEquivalent = ""
            alert.buttons[2].keyEquivalent = "\u{1b}"
        }
        DebugLog.shared.record(.lifecycle, "Quit asked while a batch runs; showing the alert")
        alert.beginSheetModal(for: window) { [weak self] response in
            let index = response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
            MainActor.assumeIsolated {
                self?.quitChoice(QuitChoice(buttonIndex: index), fromTerminate: fromTerminate)
            }
        }
        return true
    }

    private func quitChoice(_ choice: QuitChoice, fromTerminate: Bool) {
        if terminating {
            // The batch already ended and MKVForge is quitting.
            if fromTerminate { replyToTerminate(true) }
            return
        }
        switch choice {
        case .finishCurrentFile:
            DebugLog.shared.record(.lifecycle, "Quit choice: Finish Current File")
            if fromTerminate { replyToTerminate(false) }
            guard workflow.activity.isBatch else {
                // The batch ended while the alert was up: nothing left to finish.
                finishTerminating()
                return
            }
            let needsStop = workflow.finishThenQuit()
            if needsStop {
                runner?.requestStop()
                mutate(workflow.batch?.mode ?? activeMode) { $0.markCancelling() }
            }
            announce(QuitFlow.willQuitAnnouncement)
        case .quit:
            DebugLog.shared.record(.lifecycle, "Quit choice: Quit (hard stop)")
            hardStopThenQuit()
        case .cancel:
            DebugLog.shared.record(.lifecycle, "Quit choice: Cancel")
            if fromTerminate { replyToTerminate(false) }
        }
    }

    /// Kills the in-flight mkvmerge by cancelling the run task. `MKVMergeLiveRun`
    /// terminates the process and the runner deletes the temp. `returnToReady` is
    /// the Force Cancel flag (the row goes back to Ready). Quit leaves it false,
    /// so that row stays cancelled. Safe to call twice.
    private func killCurrentWork(returnToReady: Bool) {
        if returnToReady {
            runner?.requestImmediateStop()
        }
        runTask?.cancel()
    }

    /// Kills mkvmerge and deletes the unfinished file (the core does both on task
    /// cancel), waits briefly for that, then quits.
    private func hardStopThenQuit() {
        terminating = true
        scanTask?.cancel()
        killCurrentWork(returnToReady: false)
        let task = runTask
        Task {
            let deadline = Date().addingTimeInterval(3)
            while self.workflow.activity.isBatch, Date() < deadline {
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
            if task != nil, self.workflow.activity.isBatch {
                DebugLog.shared.record(.lifecycle, "Hard stop still running after 3 s; quitting anyway", isWarning: true)
            }
            self.finishTerminating()
        }
    }

    private func finishTerminating() {
        terminating = true
        let wasAwaitingReply = awaitingTerminateReply
        if let window = mainWindow, let sheet = window.attachedSheet {
            // The alert's completion sees `terminating` and only answers a pending ⌘Q.
            window.endSheet(sheet, returnCode: .abort)
        }
        if wasAwaitingReply {
            replyToTerminate(true)
        } else {
            NSApp.terminate(nil)
        }
    }

    private func replyToTerminate(_ quit: Bool) {
        guard awaitingTerminateReply else { return }
        awaitingTerminateReply = false
        if quit { terminating = true }
        NSApp.reply(toApplicationShouldTerminate: quit)
    }

    public func willTerminate() {
        scanTask?.cancel()
        runTask?.cancel()
        removeKeyMonitors()
    }

    // MARK: Debug log

    /// Help menu. The file lands on the Desktop, with a save panel if that fails.
    public func exportDebugLog() {
        let summary = settings.summary
        let status = toolStatus
        Task {
            let environment = await Task.detached(priority: .userInitiated) {
                DebugMachine.environment(settings: summary, toolStatus: status)
            }.value
            let name = DebugLogDocument.fileName(appName: AppIdentity.name, at: Date())
            DebugLog.shared.record(.lifecycle, "Exporting debug log \(name)")
            let text = DebugLogDocument.document(
                appName: AppIdentity.name,
                environment: environment,
                logText: DebugLog.shared.recentText(),
                homeDirectory: NSHomeDirectory()
            )
            DebugLogExporter.write(text: text, fileName: name)
        }
    }

    private func logLaunch() {
        let system = ProcessInfo.processInfo.operatingSystemVersionString
        DebugLog.shared.record(.lifecycle, "Launched \(AppVersion.marketing) (\(AppVersion.build)), \(system)")
        DebugLog.shared.record(.lifecycle, "Settings \(settings.summary)")
    }

    // MARK: VoiceOver

    func announce(_ text: String) {
        AccessibilityNotification.Announcement(text).post()
    }
}
