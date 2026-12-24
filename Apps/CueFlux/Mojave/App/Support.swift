import AppKit
import CueFluxMojaveCore
import Darwin
import Foundation

/// Finder reveal for the Mojave fork. macOS 10.14 `NSWorkspace.selectFile`.
enum Reveal {
    static func selectFile(path: String) {
        _ = NSWorkspace.shared.selectFile(path, inFileViewerRootedAtPath: "")
    }

    static func selectFolder(path: String) {
        _ = NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: path)
    }
}

enum FileSizeText {
    static func string(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
}

enum AppVersion {
    static var marketing: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
    }

    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
    }
}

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

enum FlaggedCSVExporter {
    static func export(files: [ScannedFile], folderName: String) {
        let panel = NSSavePanel()
        panel.prompt = "Export"
        panel.message = "Exports the files that need attention: End, Missing, Corrupt and Unreadable."
        panel.nameFieldStringValue = FlaggedCSV.defaultFileName(folderName: folderName, date: Date())
        panel.canCreateDirectories = true
        panel.allowedFileTypes = ["csv"]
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
        let message = "The Desktop copy failed (\(reason(desktopError))). Choose where to save the log."
        guard let url = chooseDestination(fileName: fileName, message: message) else { return }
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

    /// macOS 10.14 save panel. `allowedFileTypes` is the 10.14 API (`UTType` is not).
    private static func chooseDestination(fileName: String, message: String) -> URL? {
        let panel = NSSavePanel()
        panel.allowedFileTypes = ["txt"]
        panel.nameFieldStringValue = fileName
        panel.title = "Export Debug Log"
        panel.prompt = "Export"
        panel.message = message
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK else { return nil }
        return panel.url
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
            Reveal.selectFile(path: url.path)
        }
    }

    private static func reason(_ error: Error) -> String {
        let text = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "The file could not be written." }
        return trimmed
    }
}

/// Folder open panel for macOS 10.14. Replaces the MediaUI helper the modern app uses.
enum FilePanels {
    static func chooseFolder(
        title: String,
        message: String,
        prompt: String,
        directoryURL: URL?,
        attachedTo window: NSWindow?,
        completion: @escaping (URL?) -> Void
    ) {
        let panel = NSOpenPanel()
        panel.title = title
        panel.message = message
        panel.prompt = prompt
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.directoryURL = directoryURL
        let finish: (NSApplication.ModalResponse) -> Void = { response in
            completion(response == .OK ? panel.url : nil)
        }
        if let window {
            panel.beginSheetModal(for: window, completionHandler: finish)
        } else {
            finish(panel.runModal())
        }
    }
}

/// Logs exceptions AppKit catches without quitting. main.swift starts the app with this class.
final class CueFluxApplication: NSApplication {
    override func reportException(_ exception: NSException) {
        DebugLog.shared.record(
            .error,
            BreadcrumbText.caughtException(name: exception.name.rawValue, reason: exception.reason),
            isError: true
        )
        super.reportException(exception)
    }
}

/// Clean-exit marker, crash breadcrumbs and the hang monitor for this run.
final class RunDiagnostics {
    static let shared = RunDiagnostics()
    static var crashFile: URL?

    let paths = DiagnosticsPaths(folder: DebugLog.libraryLogsDirectory(appName: "CueFlux"))
    /// Set at launch when the last run did not quit cleanly. The relaunch prompt uses it later.
    private(set) var previousRun: PreviousRunReport?
    /// The model's activity text for the marker.
    var activity: () -> String = { "launching" }
    private var monitor: UnresponsiveMonitor?
    private var refreshTimer: Timer?
    private var relaunchPrompt: RelaunchPromptController?
    private var tokens: [NSObjectProtocol] = []
    /// Sleep, wake, and volume events. Not the main queue, so they still log while the window is stuck.
    private let telemetryEvents: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "CueFlux telemetry events"
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .utility
        return queue
    }()
    private let launch = UUID().uuidString
    private let launched = Date()

    var mainLag: Double { return monitor?.waiting ?? 0 }

    func start() {
        previousRun = ExitMarker.takeReport(paths)
        if let report = previousRun {
            DebugLog.shared.record(
                .lifecycle,
                "Previous run ended abnormally (\(report.exit.rawValue)); last activity: \(report.snapshot?.activity ?? "unknown")",
                isWarning: true
            )
        }
        ExitMarker.write(snapshot("launching"), to: paths)
        SignalTrap.arm(writingTo: paths.crash.path)
        RunDiagnostics.crashFile = paths.crash
        NSSetUncaughtExceptionHandler { exception in
            let text = BreadcrumbText.exception(
                name: exception.name.rawValue,
                reason: exception.reason,
                stack: exception.callStackSymbols,
                at: Date()
            )
            DebugLog.shared.record(.error, text, isError: true)
            if let url = RunDiagnostics.crashFile {
                BreadcrumbText.append(text, to: url)
            }
        }
        let paths = self.paths
        let monitor = UnresponsiveMonitor(report: { event in RunDiagnostics.handle(event, paths: paths) })
        monitor.begin()
        self.monitor = monitor
        LagReadout.shared.install { [weak monitor] in
            monitor?.waiting ?? 0
        }
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        let center = NSWorkspace.shared.notificationCenter
        tokens.append(center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in
            monitor.willSleep()
        })
        tokens.append(center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            monitor.didWake()
        })
        observeTelemetry(on: center)
        let telemetryQueue = DispatchQueue(label: "cueflux.telemetry", qos: .utility)
        SystemTelemetry.shared.start(queue: telemetryQueue) { message, isWarning in
            DebugLog.shared.record(.lifecycle, message, isWarning: isWarning)
        }
        SystemTelemetry.shared.installMemoryPressureSource(on: telemetryQueue)
    }

    /// Mount, sleep, and screen events on a background queue. The main-queue sleep observers stay as they are.
    private func observeTelemetry(on center: NotificationCenter) {
        let queue = telemetryEvents
        func watch(_ name: Notification.Name, body: @escaping (Notification) -> Void) {
            tokens.append(center.addObserver(forName: name, object: nil, queue: queue, using: body))
        }
        watch(NSWorkspace.willSleepNotification) { _ in
            SystemTelemetry.shared.noteGoingToSleep()
        }
        watch(NSWorkspace.didWakeNotification) { _ in
            SystemTelemetry.shared.noteWoke()
        }
        watch(NSWorkspace.screensDidSleepNotification) { _ in
            SystemTelemetry.shared.noteScreenSleep()
        }
        watch(NSWorkspace.screensDidWakeNotification) { _ in
            SystemTelemetry.shared.noteScreenWake()
        }
        watch(NSWorkspace.didMountNotification) { note in
            SystemTelemetry.shared.noteVolumeMounted(Self.volumeName(from: note))
        }
        watch(NSWorkspace.didUnmountNotification) { note in
            SystemTelemetry.shared.noteVolumeUnmounted(Self.volumeName(from: note))
        }
        watch(NSWorkspace.didRenameVolumeNotification) { note in
            SystemTelemetry.shared.noteVolumeRenamed(Self.volumeName(from: note))
        }
    }

    private static func volumeName(from notification: Notification) -> String {
        guard let url = notification.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL else {
            return "unknown"
        }
        let name = VolumeCapacity.name(of: url)
        if !name.isEmpty { return name }
        let last = url.lastPathComponent
        if !last.isEmpty { return last }
        return "unknown"
    }

    /// Shows the prompt once per launch after an abnormal exit. Call once the main window is up.
    func presentRelaunchPrompt(window: NSWindow?, debugLog: @escaping (@escaping (String) -> Void) -> Void) {
        guard relaunchPrompt == nil, let report = previousRun else { return }
        let paths = self.paths
        let controller = RelaunchPromptController(report: report, window: window, debugLog: debugLog) { resolution in
            if resolution.clearsMarkers { ExitMarker.clearLastRun(paths) }
        }
        relaunchPrompt = controller
        controller.start()
    }

    /// Clean quit: stop timers and remove the marker.
    func stop() {
        // Quitting while the prompt is up counts as Not Now.
        if relaunchPrompt?.isShowing == true { ExitMarker.clearLastRun(paths) }
        refreshTimer?.invalidate()
        refreshTimer = nil
        monitor?.end()
        let center = NSWorkspace.shared.notificationCenter
        for token in tokens {
            center.removeObserver(token)
        }
        tokens.removeAll()
        SystemTelemetry.shared.stop()
        ExitMarker.clear(paths)
    }

    func refresh() {
        let current = activity()
        DiagnosticsActivityMemory.shared.set(current)
        ExitMarker.refresh(snapshot(current), at: paths)
    }

    private func snapshot(_ activity: String) -> RunSnapshot {
        return RunSnapshot(
            launch: launch,
            appVersion: AppVersion.marketing,
            appBuild: AppVersion.build,
            processID: ProcessInfo.processInfo.processIdentifier,
            launched: launched,
            written: Date(),
            activity: activity
        )
    }

    /// Called on the monitor's utility queue. The in-memory activity is current; `running.json` is only a fallback.
    static func handle(_ event: MonitorEvent, paths: DiagnosticsPaths) {
        let marker = ExitMarker.read(paths.marker)?.activity
        let activity = HangActivity.choose(memory: DiagnosticsActivityMemory.shared.current(), marker: marker)
        switch event {
        case let .stalled(seconds):
            DebugLog.shared.record(.lifecycle, HangActivity.unresponsive(seconds: seconds, activity: activity), isWarning: true)
        case let .markerDue(seconds):
            DebugLog.shared.record(.error, "Main queue unresponsive \(seconds) s; wrote hang marker", isError: true)
            let stamp = ISO8601DateFormatter().string(from: Date())
            BreadcrumbText.append(HangActivity.marker(seconds: seconds, activity: activity, at: stamp), to: paths.hang)
        case let .answeredAfter(seconds):
            DebugLog.shared.record(.lifecycle, "Main queue responsive again after \(seconds) s")
        }
    }
}

/// Email, export, or dismiss the log from the previous run.
final class RelaunchPromptController: NSObject, NSSharingServiceDelegate {
    private let report: PreviousRunReport
    private weak var window: NSWindow?
    private let debugLog: (@escaping (String) -> Void) -> Void
    private let onResolved: (RelaunchResolution) -> Void
    private static let crashReportsCloseCode = NSApplication.ModalResponse(rawValue: 9001)

    private(set) var isShowing = false
    private var entries: [ZipEntry] = []
    private var promptAlert: NSAlert?
    private var sharingService: NSSharingService?
    private var temporaryZipURL: URL?

    init(report: PreviousRunReport, window: NSWindow?, debugLog: @escaping (@escaping (String) -> Void) -> Void, onResolved: @escaping (RelaunchResolution) -> Void) {
        self.report = report
        self.window = window
        self.debugLog = debugLog
        self.onResolved = onResolved
        super.init()
    }

    func start() {
        isShowing = true
        present()
    }

    /// `debugLog` runs on the main queue and calls back on the main queue.
    private func present() {
        let begin = { [weak self] in
            guard let self = self else { return }
            self.debugLog { [weak self] text in
                guard let self = self else { return }
                self.show(entries: DiagnosticsBundle.entries(
                    debugLog: text,
                    previousRunFiles: self.report.attachments,
                    date: Date()
                ))
            }
        }
        if Thread.isMainThread {
            begin()
        } else {
            DispatchQueue.main.async(execute: begin)
        }
    }

    private func show(entries: [ZipEntry]) {
        self.entries = entries
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = RelaunchCopy.title(for: report.exit)
        alert.informativeText = RelaunchCopy.informative(for: report.exit, filesAvailable: !entries.isEmpty)

        let email = alert.addButton(withTitle: RelaunchCopy.emailTitle)
        email.setAccessibilityIdentifier("cueflux.relaunchAlert.email")
        let export = alert.addButton(withTitle: RelaunchCopy.exportTitle)
        export.setAccessibilityIdentifier("cueflux.relaunchAlert.export")
        let notNow = alert.addButton(withTitle: RelaunchCopy.notNowTitle)
        notNow.keyEquivalent = "\u{1b}"
        notNow.setAccessibilityIdentifier("cueflux.relaunchAlert.notNow")
        if entries.isEmpty {
            email.isEnabled = false
            export.isEnabled = false
            email.keyEquivalent = ""
        }

        alert.window.setAccessibilityIdentifier("cueflux.relaunchAlert")
        alert.accessoryView = crashReportsButton()
        promptAlert = alert

        if let window = window {
            alert.beginSheetModal(for: window, completionHandler: { [weak self] response in
                self?.handle(response)
            })
        } else {
            handle(alert.runModal())
        }
    }

    private func crashReportsButton() -> NSButton {
        let title = RelaunchCopy.crashReportsTitle
        let button = NSButton(title: title, target: self, action: #selector(showCrashReports(_:)))
        button.isBordered = false
        button.alignment = .left
        let attributed = NSMutableAttributedString(string: title)
        let range = NSRange(location: 0, length: attributed.length)
        attributed.addAttribute(.foregroundColor, value: NSColor.linkColor, range: range)
        attributed.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: range)
        button.attributedTitle = attributed
        button.setAccessibilityRole(.link)
        button.setAccessibilityLabel(title)
        button.setAccessibilityIdentifier("cueflux.relaunchAlert.crashReports")
        button.sizeToFit()
        return button
    }

    @objc private func showCrashReports(_ sender: Any?) {
        let folder = URL(fileURLWithPath: DiagnosticsPaths.realHome(), isDirectory: true)
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Logs", isDirectory: true)
            .appendingPathComponent("DiagnosticReports", isDirectory: true)
        if NSWorkspace.shared.open(folder) { return }
        guard let alert = promptAlert else { return }
        if let window = window {
            window.endSheet(alert.window, returnCode: Self.crashReportsCloseCode)
        } else {
            NSApp.stopModal(withCode: Self.crashReportsCloseCode)
        }
    }

    private func handle(_ response: NSApplication.ModalResponse) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            if response.rawValue == Self.crashReportsCloseCode.rawValue {
                self.showCrashReportsFailed()
                return
            }
            if response == .alertFirstButtonReturn {
                self.sendEmail(entries: self.entries)
            } else if response == .alertSecondButtonReturn {
                self.exportZip(entries: self.entries, message: RelaunchCopy.exportPanelMessage)
            } else {
                self.finish(.notNow)
            }
        }
    }

    private func showCrashReportsFailed() {
        showWarning(
            title: RelaunchCopy.crashReportsFailedTitle,
            text: RelaunchCopy.crashReportsFailedText,
            windowID: "cueflux.relaunchAlert.crashReportsFailedAlert",
            okID: "cueflux.relaunchAlert.crashReportsFailedAlert.ok"
        ) { [weak self] in
            self?.present()
        }
    }

    private func showWarning(title: String, text: String, windowID: String, okID: String, then: @escaping () -> Void) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = text
        let ok = alert.addButton(withTitle: "OK")
        alert.window.setAccessibilityIdentifier(windowID)
        ok.setAccessibilityIdentifier(okID)
        let done: (NSApplication.ModalResponse) -> Void = { _ in
            DispatchQueue.main.async(execute: then)
        }
        if let window = window {
            alert.beginSheetModal(for: window, completionHandler: done)
        } else {
            _ = alert.runModal()
            done(.alertFirstButtonReturn)
        }
    }

    private func sendEmail(entries: [ZipEntry]) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(RelaunchCopy.zipFileName(on: Date()))
        do {
            try ZipArchive.data(for: entries).write(to: url, options: .atomic)
        } catch {
            exportZip(entries: entries, message: RelaunchCopy.mailFallbackMessage)
            return
        }
        temporaryZipURL = url
        guard let service = NSSharingService(named: .composeEmail) else {
            exportZip(entries: entries, message: RelaunchCopy.mailFallbackMessage)
            return
        }
        service.recipients = [RelaunchCopy.emailRecipient]
        service.subject = RelaunchCopy.emailSubject
        guard service.canPerform(withItems: [url]) else {
            exportZip(entries: entries, message: RelaunchCopy.mailFallbackMessage)
            return
        }
        service.delegate = self
        sharingService = service
        service.perform(withItems: [url])
    }

    func sharingService(_ sharingService: NSSharingService, didShare items: [Any]) {
        DispatchQueue.main.async { [weak self] in
            self?.finish(.emailed)
        }
    }

    func sharingService(_ sharingService: NSSharingService, didFailToShareItems items: [Any], error: Error) {
        let cancelled = (error as NSError).code == 3072
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            if cancelled {
                self.finish(.cancelled)
            } else {
                self.exportZip(entries: self.entries, message: RelaunchCopy.mailFallbackMessage)
            }
        }
    }

    private func exportZip(entries: [ZipEntry], message: String) {
        let panel = NSSavePanel()
        panel.message = message
        panel.prompt = "Export"
        panel.allowedFileTypes = ["zip"]
        panel.canCreateDirectories = true
        panel.directoryURL = URL(fileURLWithPath: DiagnosticsPaths.realHome(), isDirectory: true)
            .appendingPathComponent("Desktop", isDirectory: true)
        panel.nameFieldStringValue = RelaunchCopy.zipFileName(on: Date())
        panel.setAccessibilityIdentifier("cueflux.relaunchAlert.savePanel")
        let finishPanel: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if response != .OK {
                    self.finish(.cancelled)
                    return
                }
                guard let url = panel.url else {
                    self.finish(.failed)
                    return
                }
                self.writeZip(entries, to: url)
            }
        }
        if let window = window {
            panel.beginSheetModal(for: window, completionHandler: finishPanel)
        } else {
            finishPanel(panel.runModal())
        }
    }

    private func writeZip(_ entries: [ZipEntry], to url: URL) {
        do {
            try ZipArchive.data(for: entries).write(to: url, options: .atomic)
            finish(.exported)
        } catch {
            let folder = url.deletingLastPathComponent().lastPathComponent
            showWarning(
                title: RelaunchCopy.exportFailedTitle,
                text: RelaunchCopy.exportFailedText(
                    file: url.lastPathComponent,
                    folder: folder,
                    reason: error.localizedDescription
                ),
                windowID: "cueflux.relaunchAlert.exportFailedAlert",
                okID: "cueflux.relaunchAlert.exportFailedAlert.ok"
            ) { [weak self] in
                self?.finish(.failed)
            }
        }
    }

    private func finish(_ resolution: RelaunchResolution) {
        if let url = temporaryZipURL {
            try? FileManager.default.removeItem(at: url)
            temporaryZipURL = nil
        }
        sharingService = nil
        if resolution.showsPromptAgain {
            present()
            return
        }
        isShowing = false
        onResolved(resolution)
    }
}

