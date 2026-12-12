import AppKit
import CueFluxCore
import Darwin
import Foundation
import MediaCore
import MediaUI
import OSLog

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

    /// Clean quit: stop timers and remove the marker.
    func end() {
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
