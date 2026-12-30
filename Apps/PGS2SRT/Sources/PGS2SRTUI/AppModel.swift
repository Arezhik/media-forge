import AppKit
import Combine
import MediaCore
import MediaUI
import Foundation
import PGSCore
import UniformTypeIdentifiers
import UserNotifications
import VisionOCR

/// Owns the queue, the open panel, and notifications. The window watches this object.
/// Conversion itself goes through `TranscriptionPipeline`, on a background task.
@MainActor
public final class AppModel: ObservableObject {
    @Published private(set) var items: [ConversionItem] = []
    @Published private(set) var banners: [String] = []
    /// Unsupported files in the latest drop. Stays until Dismiss or Clear Finished.
    @Published private(set) var skippedDropBanner: SkippedDropBanner?
    @Published private(set) var preferences: ConversionPreferences
    @Published var selectedItemID: UUID?
    @Published private(set) var reviewRevision = 0
    @Published var reviewOpenRequest: UUID?
    @Published private(set) var batchLine: BatchLine?
    private let dock = DockProgressController()
    @Published private(set) var reviewWindows: [ReviewWindowState] = []
    private var reviewFiles: [UUID: ReviewFileModel] = [:]
    private var focusedReviewWindowID: UUID?

    private let queue: ConversionQueue
    public let defaults: UserDefaults
    public static weak var shared: AppModel?

    /// `installDeliver` wires Finder and Dock opens. The default handler keeps early files empty.
    public init(
        defaults: UserDefaults? = nil,
        installDeliver: @escaping @MainActor (@escaping ([URL]) -> Void) -> [URL] = { _ in [] }
    ) {
        let defaults = defaults ?? UITestingLaunch.defaults
        self.defaults = defaults
        DebugLog.shared.configure(
            appName: AppIdentity.name,
            directory: DebugLog.libraryLogsDirectory(appName: AppIdentity.name),
            mirror: { AppLog.write($0) }
        )
        let preferences = ConversionPreferenceStore.load(from: defaults)
        self.preferences = preferences
        let queue = ConversionQueue(preferences: preferences, services: Self.makeServices())
        self.queue = queue
        queue.onChange = { [weak self] in
            self?.refresh()
        }
        queue.onBatchStarted = { [weak self] in
            guard let self else { return }
            self.dock.beginBatch()
            if self.preferences.batchNotification != .never {
                BatchNotifier.requestPermissionIfNeeded()
            }
        }
        queue.onBatchFinished = { [weak self] outcome in
            guard let self else { return }
            let summary = self.queue.batchLine?.text ?? ""
            self.dock.finishBatch(failed: outcome.failed, notifications: self.preferences.batchNotification)
            BatchNotifier.announce(
                summary: summary,
                failed: outcome.failed,
                policy: self.preferences.batchNotification
            )
        }
        queue.onMeter = { [weak self] meter in
            self?.dock.update(meter)
        }
        queue.confirmReplace = { path in
            await OverwritePrompt.ask(outputPath: path)
        }
        logLaunch()
        IssueDiagnosticLog.start(version: AppVersion.marketing, build: AppVersion.build)
        BatchNotifier.install()
        AppModel.shared = self
        let pending = installDeliver { urls in
            let urls = urls
            Task { @MainActor in
                AppModel.shared?.importURLs(urls)
            }
        }
        if !pending.isEmpty {
            importURLs(pending)
        }
        logToolDetection()
        applyUITestingLaunch()
    }

    /// Help menu and the corner button. The file lands on the Desktop, with a save panel if that fails.
    public func exportDebugLog() {
        let settings = preferences.logDescription
        Task {
            let environment = await Task.detached(priority: .userInitiated) {
                DebugMachine.environment(settings: settings)
            }.value
            let name = DebugLogDocument.fileName(appName: AppIdentity.name, at: Date())
            let destination = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
                .appendingPathComponent("Desktop", isDirectory: true)
                .appendingPathComponent(name)
            DebugLog.shared.record(.lifecycle, "Exporting debug log to \(destination.path)")
            IssueDiagnosticLog.flush()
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
        DebugLog.shared.record(.lifecycle, "Settings \(preferences.logDescription)")
    }

    private func logToolDetection() {
        Task { @MainActor in
            let found = await Task.detached(priority: .utility) { () -> String? in
                guard let tools = MKVToolNix.locate() else { return nil }
                let version = MKVToolNix.version(of: tools.mkvmerge) ?? "unknown"
                return "MKVToolNix found mkvmerge \(tools.mkvmerge), mkvextract \(tools.mkvextract), version \(version)"
            }.value
            if let found {
                DebugLog.shared.record(.mkv, found)
            } else {
                DebugLog.shared.record(.mkv, "MKVToolNix not found", isError: true)
            }
        }
    }

    public var hasCancellableWork: Bool {
        items.contains(where: \.status.isActive)
    }

    public var isJobRunning: Bool {
        hasCancellableWork
    }

    /// Done, failed, skipped, and cancelled rows can leave the list.
    public var canClearFinished: Bool {
        items.contains(where: \.status.isRemovable)
    }

    var settingsSummary: String {
        let language = LanguageChoices.label(for: preferences.language)
        let place: String
        switch preferences.placement {
        case .nextToSource:
            place = "next to the source file"
        case let .folder(path):
            place = path.isEmpty ? "choose a folder in Settings" : path
        }
        let italics = preferences.experimentalItalics ? " · Experimental italics on" : ""
        let workload = preferences.workloadSummary(probedCores: MachineCoreProbe.performanceCores())
        return "\(language) · \(place) · \(workload)\(italics)"
    }

    func importURLs(_ urls: [URL]) {
        add(paths: urls.map(\.path))
    }

    func add(paths: [String]) {
        queue.add(paths: paths)
        refresh()
    }

    func cancel(id: UUID) {
        queue.cancel(id: id)
    }

    public func cancelAll() {
        queue.cancelAll()
    }

    func remove(id: UUID) {
        queue.remove(id: id)
    }

    public func clearFinished() {
        queue.clearFinished()
    }

    func dismissBanner(at index: Int) {
        queue.dismissBanner(at: index)
    }

    func dismissSkippedDropBanner() {
        queue.dismissSkippedDropBanner()
    }

    func reveal(_ item: ConversionItem) {
        guard case let .done(_, _, path) = item.status else { return }
        reveal(path: path, sourcePath: item.sourcePath)
    }

    func reveal(track: ConversionTrack, in item: ConversionItem) {
        guard case let .done(_, _, path) = track.status else { return }
        reveal(path: path, sourcePath: item.sourcePath)
    }

    private func reveal(path: String, sourcePath: String) {
        switch RevealFollowUp.plan(
            outputPath: path,
            sourcePath: sourcePath,
            fileExists: { Self.regularFileExists($0) },
            directoryExists: { Self.directoryExists($0) },
        ) {
        case let .showFile(path):
            let url = URL(fileURLWithPath: path)
            if IssueDiagnosticLog.enabled {
                DebugLog.shared.record(
                    .diagnostic,
                    "Reveal \(url.path) api=NSWorkspace.selectFile(_:inFileViewerRootedAtPath:)"
                )
            }
            // An empty root selects the file in the main viewer. A parent folder opens a new one.
            Reveal.selectFile(path: url.path)
        case let .alert(alert):
            let source = sourcePath
            Task { @MainActor in
                let choice = await RevealPrompt.ask(alert)
                self.followUp(choice, alert: alert, source: source)
            }
        }
    }

    private func followUp(_ choice: RevealButton, alert: RevealAlert, source: String) {
        switch choice {
        case .showFolder:
            guard alert.folderExists, !alert.outputFolder.isEmpty else { return }
            NSWorkspace.shared.open(URL(fileURLWithPath: alert.outputFolder, isDirectory: true))
        case .convertAgain:
            if let folder = RevealFollowUp.restoredFolder(for: alert) {
                try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
                queue.add(paths: [source], outputFolder: folder)
            } else {
                add(paths: [source])
            }
        case .cancel, .ok:
            break
        }
    }

    nonisolated private static func regularFileExists(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && !isDirectory.boolValue
    }

    nonisolated private static func directoryExists(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    public func showOpenPanel() {
        guard let urls = FilePanels.chooseFiles(
            title: "Open Subtitles",
            message: "Choose .sup files, .mkv files, or a folder.",
            prompt: "Open",
            canChooseDirectories: true,
            allowsMultipleSelection: true,
            allowedContentTypes: Self.openableTypes
        ) else { return }
        importURLs(urls)
    }

    func chooseOutputFolder() -> String? {
        FilePanels.chooseFolder(
            title: "Output Folder",
            message: "Converted .srt files will be written in this folder.",
            prompt: "Choose",
            canCreateDirectories: true
        )?.path
    }

    func updatePreferences(_ preferences: ConversionPreferences) {
        let preferences = preferences.normalized
        let changed = preferences != self.preferences
        self.preferences = preferences
        queue.preferences = preferences
        if changed {
            DebugLog.shared.record(.lifecycle, "Settings \(preferences.logDescription)")
        }
    }

    /// `--uitesting` only. Apply `UITEST_OUTPUT_DIR` as the chosen output
    /// folder and `UITEST_INPUT_DIR` as if it had been opened or dropped.
    /// An empty input folder produces the usual "no .sup or .mkv files"
    /// banner and does not start a conversion.
    private func applyUITestingLaunch() {
        if let output = UITestingLaunch.outputDirectory() {
            var preferences = self.preferences
            preferences.placement = .folder(output.path)
            ConversionPreferenceStore.save(preferences, to: defaults)
            updatePreferences(preferences)
        }
        if let input = UITestingLaunch.inputDirectory() {
            add(paths: [input.path])
        }
        let extra = UITestingLaunch.extraPaths()
        if !extra.isEmpty {
            add(paths: extra)
        }
    }

    private func refresh() {
        items = queue.items
        banners = queue.banners
        skippedDropBanner = queue.skippedDropBanner
        batchLine = queue.batchLine
        let ids = Set(reviewIDs(in: items))
        for id in ids where reviewFiles[id] == nil && queue.hasReview(for: id) {
            reviewFiles[id] = ReviewFileModel(itemID: id, queue: queue) { [weak self] in
                self?.reviewRevision &+= 1
            }
        }
        for id in reviewFiles.keys where !ids.contains(id) {
            reviewFiles[id] = nil
        }
        if let selectedItemID, !owns(selectedItemID) {
            self.selectedItemID = nil
        }
        if IssueDiagnosticLog.enabled {
            IssueDiagnosticLog.recordModelRefresh(items: items, hasReviewsNeedingSave: hasReviewsNeedingSave())
        }
    }

    private func reviewIDs(in items: [ConversionItem]) -> [UUID] {
        items.flatMap { item in
            if item.tracks.isEmpty { return [item.id] }
            return [item.id] + item.tracks.map(\.id)
        }
    }

    func owns(_ id: UUID) -> Bool {
        items.contains { $0.id == id || $0.tracks.contains { $0.id == id } }
    }

    func reviewTitle(for id: UUID) -> String? {
        queue.reviewTitle(for: id)
    }

    func reviewTrackNumber(for id: UUID) -> Int? {
        queue.reviewTrackNumber(for: id)
    }

    func displayName(for id: UUID) -> String {
        if let item = items.first(where: { $0.id == id || $0.tracks.contains { $0.id == id } }) {
            return item.name
        }
        return "Subtitles"
    }

    func setSelectedTracks(id: UUID, trackIDs: [Int]) {
        queue.setSelectedTracks(id: id, trackIDs: trackIDs)
    }

    func confirmTrackSelection(id: UUID) {
        queue.confirmTrackSelection(id: id)
    }

    func removeTrack(itemID: UUID, trackID: UUID) {
        queue.removeTrack(itemID: itemID, trackID: trackID)
    }

    func reviewFile(for id: UUID) -> ReviewFileModel? {
        reviewFiles[id]
    }

    func summary(for item: ConversionItem) -> ReviewRowSummary? {
        reviewFiles[item.id]?.summary
    }

    func summary(forReview id: UUID) -> ReviewRowSummary? {
        reviewFiles[id]?.summary
    }

    func requestReview(itemID: UUID, newWindow: Bool) {
        guard queue.hasReview(for: itemID) else { return }
        selectedItemID = itemID
        let windowID: UUID
        if !newWindow, let focused = focusedReviewWindowID,
           let state = reviewWindows.first(where: { $0.id == focused }) {
            state.itemID = itemID
            windowID = state.id
        } else if !newWindow, let existing = reviewWindows.first {
            existing.itemID = itemID
            windowID = existing.id
        } else {
            let state = ReviewWindowState(itemID: itemID)
            reviewWindows.append(state)
            windowID = state.id
        }
        focusedReviewWindowID = windowID
        reviewOpenRequest = windowID
    }

    func closeReviewWindow(_ id: UUID) {
        reviewWindows.removeAll { $0.id == id }
        if focusedReviewWindowID == id {
            focusedReviewWindowID = reviewWindows.last?.id
        }
    }

    func noteReviewWindowKey(_ id: UUID) {
        focusedReviewWindowID = id
    }

    var finishedReviewCount: Int {
        reviewFiles.keys.filter { owns($0) }.count
    }

    public func hasReviewsNeedingSave() -> Bool {
        reviewFiles.values.contains { $0.document.needsWriting }
    }

    func batchEntries() -> [ReviewQueueEntry] {
        var entries: [ReviewQueueEntry] = []
        for item in items {
            let ids = item.tracks.isEmpty ? [item.id] : item.tracks.map(\.id)
            for id in ids {
                guard let file = reviewFiles[id] else { continue }
                let document = file.document
                entries.append(ReviewQueueEntry(
                    id: id,
                    needsReview: ReviewBatchOrder.needsReview(
                        problemCount: document.ocrFailedCount + document.lowConfidenceCount,
                        needsWriting: document.needsWriting
                    )
                ))
            }
        }
        return entries
    }

    func nextReviewFile(after id: UUID) -> UUID? {
        ReviewBatchOrder.nextReviewFile(after: id, in: batchEntries())
    }

    func batchPosition(for id: UUID) -> (index: Int, total: Int)? {
        ReviewBatchOrder.position(of: id, in: batchEntries())
    }

    public func discardAllUnsavedEdits() {
        for file in reviewFiles.values {
            file.discardUnsavedEdits()
        }
    }

    func resolveUnsavedEdits(for itemID: UUID, host: NSWindow?) async -> Bool {
        guard let file = reviewFiles[itemID], file.document.hasUnsavedEdits else { return true }
        let name = queue.reviewTitle(for: itemID) ?? ReviewFormat.title(for: displayName(for: itemID))
        switch await UnsavedPrompt.ask(fileName: name, host: host) {
        case .cancel:
            return false
        case .discard:
            file.discardUnsavedEdits()
            return true
        case .save:
            return await saveReview(itemID: itemID, host: host)
        }
    }

    func saveReview(itemID: UUID, host: NSWindow?) async -> Bool {
        guard let file = reviewFiles[itemID] else { return false }
        let path = file.savedPath ?? file.plannedPath
        guard !path.isEmpty else { return false }
        return await writeReview(file, to: path, host: host)
    }

    func saveReviewAs(itemID: UUID, host: NSWindow?) async -> Bool {
        guard let file = reviewFiles[itemID] else { return false }
        let suggested = file.savedPath ?? file.plannedPath
        guard let path = chooseSavePath(suggested: suggested) else { return false }
        return await writeReview(file, to: path, host: host)
    }

    public func saveAllReviewed() async {
        let host = NSApp.keyWindow
        for entry in batchEntries() where reviewFiles[entry.id]?.document.needsWriting == true {
            let saved = await saveReview(itemID: entry.id, host: host)
            if !saved { return }
        }
    }

    private func writeReview(_ file: ReviewFileModel, to path: String, host: NSWindow?) async -> Bool {
        let name = queue.reviewTitle(for: file.itemID) ?? ReviewFormat.title(for: displayName(for: file.itemID))
        DebugLog.shared.record(.lifecycle, "Review save started \(name)")
        if IssueDiagnosticLog.enabled {
            IssueDiagnosticLog.recordSave(phase: "begin", result: nil, dirty: file.document.hasUnsavedEdits)
        }
        let plan = ReviewWritePlanner.plan(
            path: path,
            plannedPath: file.plannedPath,
            savedPath: file.savedPath,
            fileExists: { FileManager.default.fileExists(atPath: $0) },
            remembered: queue.rememberedOverwriteChoice
        )
        switch plan {
        case .leaveExisting:
            DebugLog.shared.record(.lifecycle, "Review save left the existing file \(name)")
            IssueDiagnosticLog.recordSave(phase: "end", result: "skipped", dirty: nil)
            return false
        case .confirmReplace:
            switch await OverwritePrompt.ask(outputPath: path, host: host) {
            case let .replace(applyToAll):
                if applyToAll {
                    queue.rememberOverwriteAnswer(.replace(applyToAll: true))
                }
            case let .skip(applyToAll):
                if applyToAll {
                    queue.rememberOverwriteAnswer(.skip(applyToAll: true))
                }
                DebugLog.shared.record(.lifecycle, "Review save skipped \(name)")
                IssueDiagnosticLog.recordSave(phase: "end", result: "skipped", dirty: nil)
                return false
            case .cancel:
                DebugLog.shared.record(.lifecycle, "Review save cancelled \(name)")
                IssueDiagnosticLog.recordSave(phase: "end", result: "cancelled", dirty: nil)
                return false
            }
        case .write:
            break
        }
        do {
            try await queue.saveReview(id: file.itemID, to: path)
            file.noteExternalChange()
            DebugLog.shared.record(.lifecycle, "Review save finished \(name)")
            if IssueDiagnosticLog.enabled {
                IssueDiagnosticLog.recordSave(phase: "end", result: "finished", dirty: file.document.hasUnsavedEdits)
            }
            return true
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? "The .srt file could not be written."
            DebugLog.shared.record(.error, "Review save failed \(name): \(message)", isError: true)
            IssueDiagnosticLog.recordSave(phase: "end", result: "failed", dirty: nil)
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Could not save the subtitle"
            alert.informativeText = message
            alert.addButton(withTitle: "OK")
            if let host {
                await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                    alert.beginSheetModal(for: host) { _ in
                        continuation.resume()
                    }
                }
            } else {
                alert.runModal()
            }
            return false
        }
    }

    private func chooseSavePath(suggested: String) -> String? {
        let panel = NSSavePanel()
        panel.title = "Save Subtitles"
        panel.prompt = "Save"
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = URL(fileURLWithPath: suggested).lastPathComponent
        if let srt = UTType(filenameExtension: "srt") {
            panel.allowedContentTypes = [srt]
        }
        let directory = URL(fileURLWithPath: suggested).deletingLastPathComponent()
        if !directory.path.isEmpty, directory.path != "/" {
            panel.directoryURL = directory
        }
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        if url.pathExtension.isEmpty {
            return url.appendingPathExtension("srt").path
        }
        return url.path
    }

    /// Reads and writes the files the person picked. Recognition uses the shared pipeline.
    private static func makeServices() -> ConversionServices {
        ConversionServices(
            read: { path in
                let url = URL(fileURLWithPath: path)
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                return try SourceFileBytes.read(path)
            },
            write: { path, text in
                let url = URL(fileURLWithPath: path)
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                try text.write(to: url, atomically: true, encoding: .utf8)
            },
            fileExists: { Self.regularFileExists($0) },
            directoryExists: { Self.directoryExists($0) },
            listing: .live,
            convert: { work in
                try await TranscriptionPipeline.run(
                    work,
                    recognizer: VisionOCR(
                        retryIfNoText: work.retryIfNoText,
                        route: work.compute,
                        handoff: work.handoff
                    )
                )
            },
            mkv: .live
        )
    }

    private static var openableTypes: [UTType] {
        var types: [UTType] = [.folder]
        if let sup = UTType(filenameExtension: "sup") { types.append(sup) }
        if let mkv = UTType(filenameExtension: "mkv") { types.append(mkv) }
        return types
    }
}

/// The queue window, as opposed to Settings. Dock and Open With drops keep one of these.
public enum QueueWindow {
    public static let marker = NSUserInterfaceItemIdentifier("pgs2srt.queue")

    @MainActor
    public static func keepOne() {
        let windows = NSApp.windows
            .filter { $0.identifier == marker && ($0.isVisible || $0.isMiniaturized) }
            .sorted { $0.windowNumber < $1.windowNumber }
        guard let keeper = windows.first else { return }
        for extra in windows.dropFirst() {
            extra.close()
        }
        if keeper.isMiniaturized {
            keeper.deminiaturize(nil)
        }
        keeper.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    @MainActor
    public static func frontmost() -> NSWindow? {
        let windows = NSApp.windows.filter { $0.identifier == marker && ($0.isVisible || $0.isMiniaturized) }
        return windows.first { $0.isKeyWindow } ?? windows.first
    }
}

/// Sheet that asks before Overwrite replaces an existing `.srt`.
@MainActor
enum OverwritePrompt {
    private static var active: Session?

    static func ask(outputPath: String, host: NSWindow? = nil) async -> OverwriteAnswer {
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<OverwriteAnswer, Never>) in
                let session = Session(continuation: continuation)
                active = session
                session.present(outputPath: outputPath, preferredHost: host)
            }
        } onCancel: {
            Task { @MainActor in
                active?.cancel()
            }
        }
    }

    @MainActor
    private final class Session {
        private var continuation: CheckedContinuation<OverwriteAnswer, Never>?
        private var cancelled = false
        private var alert: NSAlert?
        private var host: NSWindow?

        init(continuation: CheckedContinuation<OverwriteAnswer, Never>) {
            self.continuation = continuation
        }

        func present(outputPath: String, preferredHost: NSWindow?) {
            if cancelled {
                finish(response: .abort)
                return
            }
            let name = (outputPath as NSString).lastPathComponent
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "“\(name)” already exists."
            let folder = (outputPath as NSString).deletingLastPathComponent
            if folder.isEmpty {
                alert.informativeText = "Replacing it erases the subtitle file that is already there. Skip leaves that file alone."
            } else {
                alert.informativeText = "It is in \(folder). Replacing it erases the subtitle file that is already there. Skip leaves that file alone."
            }
            alert.addButton(withTitle: "Replace")
            alert.addButton(withTitle: "Skip")
            if alert.buttons.count > 1 {
                alert.buttons[1].keyEquivalent = "\u{1b}"
            }
            alert.showsSuppressionButton = true
            alert.suppressionButton?.title = "Apply to all"
            alert.suppressionButton?.state = .off
            self.alert = alert
            let host = preferredHost ?? QueueWindow.frontmost() ?? NSApp.keyWindow ?? NSApp.mainWindow
            self.host = host
            if let host {
                alert.beginSheetModal(for: host) { response in
                    let response = response
                    Task { @MainActor in
                        OverwritePrompt.active?.finish(response: response)
                    }
                }
            } else {
                let response = alert.runModal()
                finish(response: response)
            }
        }

        func cancel() {
            cancelled = true
            if let host, let sheet = alert?.window, host.attachedSheet === sheet {
                host.endSheet(sheet)
                return
            }
            finish(response: .abort)
        }

        func finish(response: NSApplication.ModalResponse) {
            guard let continuation else { return }
            self.continuation = nil
            if OverwritePrompt.active === self {
                OverwritePrompt.active = nil
            }
            if cancelled {
                continuation.resume(returning: .cancel)
                return
            }
            let applyToAll = alert?.suppressionButton?.state == .on
            switch response {
            case .alertFirstButtonReturn:
                continuation.resume(returning: .replace(applyToAll: applyToAll))
            default:
                continuation.resume(returning: .skip(applyToAll: applyToAll))
            }
        }
    }
}

/// Sheet shown when Reveal in Finder cannot find the finished `.srt`.
@MainActor
enum RevealPrompt {
    private static var active: Session?

    static func ask(_ alert: RevealAlert) async -> RevealButton {
        await withCheckedContinuation { (continuation: CheckedContinuation<RevealButton, Never>) in
            let session = Session(alert: alert, continuation: continuation)
            active = session
            session.present()
        }
    }

    @MainActor
    private final class Session {
        private let alertPlan: RevealAlert
        private var continuation: CheckedContinuation<RevealButton, Never>?

        init(alert: RevealAlert, continuation: CheckedContinuation<RevealButton, Never>) {
            self.alertPlan = alert
            self.continuation = continuation
        }

        func present() {
            let alert = NSAlert()
            alert.alertStyle = .informational
            alert.messageText = alertPlan.title
            alert.informativeText = alertPlan.detail
            let buttons = alertPlan.buttons.isEmpty ? [RevealButton.ok] : alertPlan.buttons
            for button in buttons {
                alert.addButton(withTitle: button.title)
            }
            if let index = buttons.firstIndex(where: { $0 == .cancel || $0 == .ok }),
               index > 0,
               alert.buttons.indices.contains(index) {
                alert.buttons[index].keyEquivalent = "\u{1b}"
            }
            let host = QueueWindow.frontmost() ?? NSApp.keyWindow ?? NSApp.mainWindow
            if let host {
                alert.beginSheetModal(for: host) { response in
                    let response = response
                    Task { @MainActor in
                        RevealPrompt.active?.finish(response: response)
                    }
                }
            } else {
                finish(response: alert.runModal())
            }
        }

        func finish(response: NSApplication.ModalResponse) {
            guard let continuation else { return }
            self.continuation = nil
            if RevealPrompt.active === self {
                RevealPrompt.active = nil
            }
            let buttons = alertPlan.buttons.isEmpty ? [RevealButton.ok] : alertPlan.buttons
            let index = response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
            let choice = buttons.indices.contains(index) ? buttons[index] : (buttons.last ?? .ok)
            continuation.resume(returning: choice)
        }
    }
}

/// Sheet that lists the PGS tracks in one MKV. Convert uses the selected track. Skip leaves the file alone.
@MainActor
enum LanguageChoices {
    static let all: [(label: String, tag: String)] = [
        ("English", "en-US"),
        ("French", "fr-FR"),
        ("German", "de-DE"),
        ("Spanish", "es-ES"),
        ("Italian", "it-IT"),
        ("Portuguese (Brazil)", "pt-BR"),
        ("Dutch", "nl-NL"),
        ("Swedish", "sv-SE"),
        ("Norwegian", "nb-NO"),
        ("Danish", "da-DK"),
        ("Finnish", "fi-FI"),
        ("Polish", "pl-PL"),
        ("Russian", "ru-RU"),
        ("Turkish", "tr-TR"),
        ("Japanese", "ja-JP"),
        ("Korean", "ko-KR"),
        ("Chinese (Simplified)", "zh-Hans"),
        ("Chinese (Traditional)", "zh-Hant")
    ]

    static func label(for tag: String) -> String {
        all.first { $0.tag == tag }?.label ?? tag
    }
}

/// Asks the first time a batch starts, and stays quiet when the person says no.
@MainActor
enum BatchNotifier {
    static let center = NotificationClickCenter()

    static func install() {
        UNUserNotificationCenter.current().delegate = center
    }

    static func requestPermissionIfNeeded() {
        Task { @MainActor in
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            guard settings.authorizationStatus == .notDetermined else { return }
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        }
    }

    static func announce(summary: String, failed: Int, policy: BatchNotificationPolicy) {
        switch policy {
        case .never:
            return
        case .onlyOnFailure where failed < 1:
            return
        case .whenBatchFinishes, .onlyOnFailure:
            break
        }
        guard !NSApp.isActive else { return }
        guard !summary.isEmpty else { return }
        let body = summary
        Task { @MainActor in
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            switch settings.authorizationStatus {
            case .authorized, .provisional:
                break
            default:
                return
            }
            let content = UNMutableNotificationContent()
            content.title = "Batch finished"
            content.body = body
            content.sound = .default
            let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
            try? await UNUserNotificationCenter.current().add(request)
        }
    }
}

/// Clicking the finish banner brings the queue window forward.
/// The delegate method stays nonisolated so the conformance does not cross the main actor.
final class NotificationClickCenter: NSObject, UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        completionHandler()
        Task { @MainActor in
            NSApp.activate(ignoringOtherApps: true)
            if let window = NSApp.windows.first(where: { $0.identifier == QueueWindow.marker }) {
                window.makeKeyAndOrderFront(nil)
            } else {
                NSApp.windows.first { $0.canBecomeMain }?.makeKeyAndOrderFront(nil)
            }
        }
    }
}
