import Foundation

public enum RelaunchCopy {
    public static let emailTitle = "Email Log to Arezhik…"
    public static let exportTitle = "Export…"
    public static let notNowTitle = "Not Now"
    public static let crashReportsTitle = "Show macOS Crash Reports"
    public static let emailRecipient = "joshuabhtech@gmail.com"
    public static let emailSubject = "CueFlux diagnostics"
    public static let exportPanelMessage = "Choose where to save the debug log and diagnostic files."
    public static let mailFallbackMessage = "Mail isn’t available. Choose where to save the debug log and diagnostic files."
    public static let exportFailedTitle = "Couldn’t export the diagnostic files"
    public static let crashReportsFailedTitle = "Couldn’t show the crash reports"
    public static let crashReportsFailedText = "The folder of macOS crash reports couldn’t be opened. It may have been moved or removed."

    public static func title(for exit: PreviousExit) -> String {
        switch exit {
        case .crashed:
            return "CueFlux quit unexpectedly last time."
        case .hung:
            return "CueFlux stopped responding last time."
        case .unexplained:
            return "CueFlux didn’t close normally last time."
        }
    }

    public static func informative(for exit: PreviousExit, filesAvailable: Bool) -> String {
        let lead: String
        switch exit {
        case .crashed:
            lead = "It crashed."
        case .hung:
            lead = "It stopped responding for 20 seconds or more."
        case .unexplained:
            lead = "It may have been force quit, or the Mac may have lost power or been shut down."
        }
        if filesAvailable {
            return lead + " The debug log and diagnostic files from that session are ready to send. Nothing is sent unless you choose to."
        }
        return lead + " The diagnostic files from that session are no longer available."
    }

    public static func exportFailedText(file: String, folder: String, reason: String) -> String {
        let detail: String
        if reason.isEmpty {
            detail = "The file could not be written."
        } else if reason.hasSuffix(".") {
            detail = reason
        } else {
            detail = reason + "."
        }
        return "“\(file)” couldn’t be saved in “\(folder)”. \(detail) Try again, or choose another folder."
    }

    public static func zipFileName(on date: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return "CueFlux Diagnostics \(formatter.string(from: date)).zip"
    }
}

public enum RelaunchResolution: Equatable {
    case emailed
    case exported
    case notNow
    case quit
    case cancelled
    case failed

    public var clearsMarkers: Bool {
        switch self {
        case .emailed, .exported, .notNow, .quit:
            return true
        case .cancelled, .failed:
            return false
        }
    }

    public var showsPromptAgain: Bool {
        switch self {
        case .cancelled, .failed:
            return true
        case .emailed, .exported, .notNow, .quit:
            return false
        }
    }
}

public enum DiagnosticsBundle {
    public static let debugLogName = "debug-log.txt"

    /// `debug-log.txt` first when the log text is not blank, then each readable previous-run file sorted by file name.
    public static func entries(debugLog: String, previousRunFiles: [URL], date: Date) -> [ZipEntry] {
        var result: [ZipEntry] = []
        if !debugLog.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            result.append(ZipEntry(name: debugLogName, data: Data(debugLog.utf8), modified: date))
        }
        let readable = previousRunFiles.compactMap { url -> ZipEntry? in
            guard let data = try? Data(contentsOf: url) else { return nil }
            return ZipEntry(name: url.lastPathComponent, data: data, modified: date)
        }
        result.append(contentsOf: readable.sorted { $0.name < $1.name })
        return result
    }
}
