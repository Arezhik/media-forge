import AppKit
import CueFluxCore
import Darwin
import Foundation
import MediaCore
import MediaUI
import OSLog
import UniformTypeIdentifiers

/// `os.Logger` categories for Console.app. Lines are already redacted.
enum AppLog {
    private static let subsystem = "com.arezhik.CueFlux"

    static func write(_ line: DebugLogLine) {
        let logger = Logger(subsystem: subsystem, category: line.category.rawValue)
        let message = line.message
        if line.isError {
            logger.error("\(message, privacy: .public)")
        } else if line.isWarning {
            logger.warning("\(message, privacy: .public)")
        } else {
            logger.info("\(message, privacy: .public)")
        }
    }
}

enum AppVersion {
    static var marketing: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
    }

    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "unknown"
    }
}

/// Machine facts for the exported header. Stays in the app so CueFluxCore has no AppKit.
enum DebugMachine {
    static func environment(settings: String) -> DebugEnvironment {
        let architecture = processArchitecture
        let rosetta = runningUnderRosetta
        return DebugEnvironment(
            appVersion: AppVersion.marketing,
            appBuild: AppVersion.build,
            operatingSystem: ProcessInfo.processInfo.operatingSystemVersionString,
            model: modelIdentifier,
            chip: DebugChip.label(architecture: architecture, runningUnderRosetta: rosetta),
            architecture: architecture,
            runningUnderRosetta: rosetta,
            facts: [],
            settings: settings
        )
    }

    private static var processArchitecture: String {
        #if arch(arm64)
        return "arm64"
        #elseif arch(x86_64)
        return "x86_64"
        #else
        return "unknown"
        #endif
    }

    /// `sysctl.proc_translated` is 1 when an Intel slice is running on Apple silicon.
    private static var runningUnderRosetta: Bool {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        let result = sysctlbyname("sysctl.proc_translated", &value, &size, nil, 0)
        return result == 0 && value == 1
    }

    private static var modelIdentifier: String {
        sysctlString("hw.model") ?? sysctlString("hw.machine") ?? "unknown"
    }

    private static func sysctlString(_ name: String) -> String? {
        var size = 0
        if sysctlbyname(name, nil, &size, nil, 0) != 0 || size <= 1 {
            return nil
        }
        var buffer = [CChar](repeating: 0, count: size)
        let status = buffer.withUnsafeMutableBufferPointer { pointer -> Int32 in
            guard let base = pointer.baseAddress else { return -1 }
            return sysctlbyname(name, base, &size, nil, 0)
        }
        guard status == 0 else { return nil }
        return String(cString: buffer)
    }
}

@MainActor
enum FlaggedCSVExporter {
    static func export(files: [ScannedFile], folderName: String) {
        let panel = NSSavePanel()
        panel.prompt = "Export"
        panel.message = "Exports the files that need attention: End, Missing, Corrupt and Unreadable."
        panel.nameFieldStringValue = FlaggedCSV.defaultFileName(folderName: folderName, date: Date())
        panel.canCreateDirectories = true
        panel.allowedContentTypes = [.commaSeparatedText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try FlaggedCSV.data(for: files).write(to: url, options: .atomic)
        } catch {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Couldn't Export CSV"
            alert.informativeText = error.localizedDescription
            alert.addButton(withTitle: "OK")
            alert.runModal()
        }
    }
}

/// Writes the debug log to the Desktop, then confirms. A save panel is the fallback.
@MainActor
enum DebugLogExporter {
    static func write(text: String, fileName: String) {
        let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        if let desktop {
            let url = desktop.appendingPathComponent(fileName)
            do {
                try text.write(to: url, atomically: true, encoding: .utf8)
                confirm(url: url, onDesktop: true)
                return
            } catch {
                saveElsewhere(text: text, fileName: fileName, desktopError: error)
                return
            }
        }
        saveElsewhere(text: text, fileName: fileName, desktopError: CocoaError(.fileWriteUnknown))
    }

    private static func saveElsewhere(text: String, fileName: String, desktopError: Error) {
        guard let url = DebugLogExport.chooseDestination(
            DebugLogExport.SaveOptions(
                fileName: fileName,
                title: "Export Debug Log",
                prompt: "Export",
                message: "The Desktop copy failed (\(reason(desktopError))). Choose where to save the log."
            )
        ) else { return }
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            confirm(url: url, onDesktop: false)
        } catch {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Couldn't export the debug log"
            alert.informativeText = reason(error)
            alert.addButton(withTitle: "OK")
            alert.runModal()
        }
    }

    private static func confirm(url: URL, onDesktop: Bool) {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "Debug log saved"
        if onDesktop {
            alert.informativeText = "Saved on the Desktop as \(url.lastPathComponent)."
        } else {
            alert.informativeText = "Saved as \(url.lastPathComponent)."
        }
        alert.addButton(withTitle: "Reveal in Finder")
        alert.addButton(withTitle: "OK")
        if alert.buttons.count > 1 {
            alert.buttons[1].keyEquivalent = "\u{1b}"
        }
        if alert.runModal() == .alertFirstButtonReturn {
            DebugLogExport.reveal(url, choice: .activateViewer)
        }
    }

    private static func reason(_ error: Error) -> String {
        let text = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "The file could not be written." }
        return trimmed
    }
}

/// Logs exceptions AppKit catches and reports without quitting. Set as NSPrincipalClass in Info.plist.
final class CueFluxApplication: NSApplication {
    override func reportException(_ exception: NSException) {
        DebugLog.shared.record(
            .error,
            CrashBreadcrumb.reportedExceptionLine(name: exception.name.rawValue, reason: exception.reason),
            isError: true
        )
        super.reportException(exception)
    }
}

/// Uncaught exceptions: write name, reason and stack to the log and the crash breadcrumb.
enum ExceptionCapture {
    nonisolated(unsafe) static var breadcrumbURL: URL?

    static func install(breadcrumbURL: URL) {
        self.breadcrumbURL = breadcrumbURL
        NSSetUncaughtExceptionHandler { exception in
            let text = CrashBreadcrumb.exceptionText(
                name: exception.name.rawValue,
                reason: exception.reason,
                symbols: exception.callStackSymbols,
                date: Date()
            )
            DebugLog.shared.record(.error, text, isError: true)
            if let url = ExceptionCapture.breadcrumbURL {
                CrashBreadcrumb.append(text, to: url)
            }
        }
    }
}

/// Clean-exit marker, crash breadcrumbs and hang watchdog for this run. Started first at launch.
@MainActor
final class DiagnosticsCapture {
    static let shared = DiagnosticsCapture()

    let marker = CleanExitMarker(directory: DebugLog.libraryLogsDirectory(appName: "CueFlux"))
    /// Set at launch when the previous run did not quit cleanly. The relaunch prompt reads this (later).
    private(set) var previousRun: LaunchDiagnosis?
    /// The model's state text for snapshots.
    var currentState: () -> String = { "launching" }
    private var watchdog: HangWatchdog?
    private var snapshotTimer: Timer?
    private var relaunchPrompt: RelaunchPromptController?
    private var observers: [NSObjectProtocol] = []
    private let launchID = UUID().uuidString
    private let startedAt = Date()

    var mainQueueLag: TimeInterval { watchdog?.mainQueueLag ?? 0 }

    func start() {
        previousRun = marker.collectPreviousRun()
        if let previousRun {
            DebugLog.shared.record(
                .lifecycle,
                "Previous run ended abnormally (\(previousRun.kind.rawValue)); last state: \(previousRun.lastSnapshot?.state ?? "unknown")",
                isWarning: true
            )
        }
        try? marker.begin(snapshot(state: "launching"))
        FatalSignalHandler.install(breadcrumbPath: marker.crashBreadcrumbURL.path)
        ExceptionCapture.install(breadcrumbURL: marker.crashBreadcrumbURL)
        let hangURL = marker.hangMarkerURL
        let runningURL = marker.runningURL
        let watchdog = HangWatchdog(onAction: { action in
            DiagnosticsCapture.handle(action, hangURL: hangURL, runningURL: runningURL)
        })
        watchdog.start()
        self.watchdog = watchdog
        snapshotTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { _ in
            Task { @MainActor in DiagnosticsCapture.shared.writeSnapshot() }
        }
        let center = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in
            watchdog.pause()
        })
        observers.append(center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            watchdog.resume()
        })
    }

    /// Shows the prompt once per launch when the last run ended abnormally. Call after the main window exists.
    func presentRelaunchPrompt(window: NSWindow?, debugLog: @escaping () async -> String) {
        guard relaunchPrompt == nil, let diagnosis = previousRun else { return }
        let controller = RelaunchPromptController(diagnosis: diagnosis, window: window, debugLog: debugLog) { [weak self] resolution in
            if resolution.clearsMarkers { self?.marker.clearPreviousRun() }
        }
        relaunchPrompt = controller
        controller.start()
    }

    /// Clean quit: stop timers and remove the marker.
    func end() {
        // Quitting while the prompt is up counts as Not Now.
        if relaunchPrompt?.isShowing == true { marker.clearPreviousRun() }
        snapshotTimer?.invalidate()
        snapshotTimer = nil
        watchdog?.stop()
        marker.end()
    }

    func writeSnapshot() {
        marker.update(snapshot(state: currentState()))
    }

    private func snapshot(state: String) -> RunStateSnapshot {
        RunStateSnapshot(
            launchID: launchID,
            version: AppVersion.marketing,
            build: AppVersion.build,
            pid: ProcessInfo.processInfo.processIdentifier,
            startedAt: startedAt,
            updatedAt: Date(),
            state: state
        )
    }

    /// Runs on the watchdog's utility queue, so it reads the last snapshot from disk.
    nonisolated static func handle(_ action: HangAction, hangURL: URL, runningURL: URL) {
        let state = CleanExitMarker.readSnapshot(runningURL)?.state ?? "unknown"
        switch action {
        case let .logSnapshot(seconds):
            DebugLog.shared.record(.lifecycle, "Main queue unresponsive \(seconds) s; state: \(state)", isWarning: true)
        case let .writeMarker(seconds):
            DebugLog.shared.record(.error, "Main queue unresponsive \(seconds) s; wrote hang marker", isError: true)
            CrashBreadcrumb.append("Main queue unresponsive \(seconds) s at \(ISO8601DateFormatter().string(from: Date())); state: \(state)\n", to: hangURL)
        case let .recovered(seconds):
            DebugLog.shared.record(.lifecycle, "Main queue responsive again after \(seconds) s")
        }
    }
}

/// The prompt after an abnormal exit: an alert sheet on the main window (design contract v2).
/// Email Log is the default (Return), Not Now is the cancel (Esc), Show macOS Crash Reports is a link.
@MainActor
final class RelaunchPromptController: NSObject, NSSharingServiceDelegate {
    private static let crashReportsFailed = NSApplication.ModalResponse(rawValue: 9001)

    private let diagnosis: LaunchDiagnosis
    private weak var window: NSWindow?
    private let debugLog: () async -> String
    private let onResolved: (RelaunchResolution) -> Void
    private var alert: NSAlert?
    private var service: NSSharingService?
    private var temporaryZip: URL?
    private var pendingEntries: [ZipEntry] = []
    private(set) var isShowing = false

    init(
        diagnosis: LaunchDiagnosis,
        window: NSWindow?,
        debugLog: @escaping () async -> String,
        onResolved: @escaping (RelaunchResolution) -> Void
    ) {
        self.diagnosis = diagnosis
        self.window = window
        self.debugLog = debugLog
        self.onResolved = onResolved
        super.init()
    }

    func start() {
        isShowing = true
        Task { await present() }
    }

    private func present() async {
        let log = await debugLog()
        let entries = DiagnosticsBundle.entries(debugLog: log, previousRunFiles: diagnosis.files, date: Date())
        show(entries: entries)
    }

    private func show(entries: [ZipEntry]) {
        let available = !entries.isEmpty
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = RelaunchCopy.title(for: diagnosis.kind)
        alert.informativeText = RelaunchCopy.informative(for: diagnosis.kind, filesAvailable: available)
        let email = alert.addButton(withTitle: RelaunchCopy.emailTitle)
        let export = alert.addButton(withTitle: RelaunchCopy.exportTitle)
        let notNow = alert.addButton(withTitle: RelaunchCopy.notNowTitle)
        notNow.keyEquivalent = "\u{1b}"
        email.setAccessibilityIdentifier("cueflux.relaunchAlert.email")
        export.setAccessibilityIdentifier("cueflux.relaunchAlert.export")
        notNow.setAccessibilityIdentifier("cueflux.relaunchAlert.notNow")
        if !available {
            email.isEnabled = false
            export.isEnabled = false
            email.keyEquivalent = ""
        }
        alert.accessoryView = makeCrashReportsLink()
        alert.window.setAccessibilityIdentifier("cueflux.relaunchAlert")
        self.alert = alert
        let handler: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            self?.handle(response, entries: entries)
        }
        if let window {
            alert.beginSheetModal(for: window, completionHandler: handler)
        } else {
            handler(alert.runModal())
        }
    }

    private func makeCrashReportsLink() -> NSButton {
        let link = NSButton(title: "", target: self, action: #selector(showCrashReports(_:)))
        link.isBordered = false
        link.alignment = .left
        link.attributedTitle = NSAttributedString(
            string: RelaunchCopy.crashReportsTitle,
            attributes: [
                .foregroundColor: NSColor.linkColor,
                .underlineStyle: NSUnderlineStyle.single.rawValue,
                .font: NSFont.systemFont(ofSize: NSFont.systemFontSize),
            ]
        )
        link.sizeToFit()
        link.setAccessibilityIdentifier("cueflux.relaunchAlert.crashReports")
        link.setAccessibilityRole(.link)
        link.setAccessibilityLabel(RelaunchCopy.crashReportsTitle)
        return link
    }

    /// Opens Finder on the macOS crash reports. The prompt stays open; on failure it closes, a failure alert shows, then it returns.
    @objc private func showCrashReports(_ sender: Any?) {
        let folder = URL(fileURLWithPath: RealHome.path(), isDirectory: true)
            .appendingPathComponent("Library/Logs/DiagnosticReports", isDirectory: true)
        if NSWorkspace.shared.open(folder) { return }
        guard let alert else { return }
        if let window {
            window.endSheet(alert.window, returnCode: Self.crashReportsFailed)
        } else {
            NSApp.stopModal(withCode: Self.crashReportsFailed)
        }
    }

    private func handle(_ response: NSApplication.ModalResponse, entries: [ZipEntry]) {
        switch response {
        case .alertFirstButtonReturn:
            DispatchQueue.main.async { self.sendEmail(entries) }
        case .alertSecondButtonReturn:
            DispatchQueue.main.async { self.exportZip(entries, message: RelaunchCopy.exportPanelMessage) }
        case Self.crashReportsFailed:
            DispatchQueue.main.async {
                self.showFailure(
                    title: RelaunchCopy.crashReportsFailedTitle,
                    text: RelaunchCopy.crashReportsFailedText,
                    identifier: "cueflux.relaunchAlert.crashReportsFailedAlert"
                ) { self.show(entries: entries) }
            }
        default:
            finish(.notNow)
        }
    }

    private func writeTemporaryZip(_ entries: [ZipEntry]) -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(RelaunchCopy.zipFileName(on: Date()))
        do {
            try ZipArchive.data(for: entries).write(to: url, options: .atomic)
            temporaryZip = url
            return url
        } catch {
            return nil
        }
    }

    private func sendEmail(_ entries: [ZipEntry]) {
        pendingEntries = entries
        guard
            let url = writeTemporaryZip(entries),
            let service = NSSharingService(named: .composeEmail),
            service.canPerform(withItems: [url])
        else {
            exportZip(entries, message: RelaunchCopy.mailFallbackMessage)
            return
        }
        service.recipients = [RelaunchCopy.emailRecipient]
        service.subject = RelaunchCopy.emailSubject
        service.delegate = self
        self.service = service
        service.perform(withItems: [url])
    }

    func sharingService(_ sharingService: NSSharingService, didShareItems items: [Any]) {
        finish(.emailed)
    }

    func sharingService(_ sharingService: NSSharingService, didFailToShareItems items: [Any], error: Error) {
        if (error as NSError).code == CocoaError.userCancelled.rawValue {
            finish(.cancelled)
        } else {
            exportZip(pendingEntries, message: RelaunchCopy.mailFallbackMessage)
        }
    }

    /// Export… and the Mail fallback: one save panel, one zip.
    private func exportZip(_ entries: [ZipEntry], message: String) {
        let panel = NSSavePanel()
        panel.message = message
        panel.prompt = "Export"
        panel.allowedContentTypes = [.zip]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = RelaunchCopy.zipFileName(on: Date())
        panel.directoryURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        panel.setAccessibilityIdentifier("cueflux.relaunchAlert.savePanel")
        let done: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard let self else { return }
            guard response == .OK, let url = panel.url else {
                self.finish(.cancelled)
                return
            }
            do {
                try ZipArchive.data(for: entries).write(to: url, options: .atomic)
                self.finish(.exported)
            } catch {
                self.showFailure(
                    title: RelaunchCopy.exportFailedTitle,
                    text: RelaunchCopy.exportFailedText(
                        file: url.lastPathComponent,
                        folder: url.deletingLastPathComponent().lastPathComponent,
                        reason: error.localizedDescription
                    ),
                    identifier: "cueflux.relaunchAlert.exportFailedAlert"
                ) { self.finish(.failed) }
            }
        }
        if let window {
            panel.beginSheetModal(for: window, completionHandler: done)
        } else {
            done(panel.runModal())
        }
    }

    private func showFailure(title: String, text: String, identifier: String, then next: @escaping () -> Void) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: "OK").setAccessibilityIdentifier(identifier + ".ok")
        alert.window.setAccessibilityIdentifier(identifier)
        let done: (NSApplication.ModalResponse) -> Void = { _ in next() }
        if let window {
            alert.beginSheetModal(for: window, completionHandler: done)
        } else {
            done(alert.runModal())
        }
    }

    /// Cancelled and failed passes bring the prompt back; the rest clear the leftovers.
    private func finish(_ resolution: RelaunchResolution) {
        if let temporaryZip {
            try? FileManager.default.removeItem(at: temporaryZip)
            self.temporaryZip = nil
        }
        service = nil
        if resolution.showsPromptAgain {
            Task { await present() }
            return
        }
        isShowing = false
        onResolved(resolution)
    }
}
