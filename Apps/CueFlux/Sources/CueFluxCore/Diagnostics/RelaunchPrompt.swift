import Foundation

/// Text for the relaunch prompt and its follow-up panels. Same copy on both builds.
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

    public static func title(for kind: AbnormalExitKind) -> String {
        switch kind {
        case .crash: return "CueFlux quit unexpectedly last time."
        case .hang: return "CueFlux stopped responding last time."
        case .unknown: return "CueFlux didn’t close normally last time."
        }
    }

    private static func firstSentence(for kind: AbnormalExitKind) -> String {
        switch kind {
        case .crash: return "It crashed."
        case .hang: return "It stopped responding for 20 seconds or more."
        case .unknown: return "It may have been force quit, or the Mac may have lost power or been shut down."
        }
    }

    public static func informative(for kind: AbnormalExitKind, filesAvailable: Bool) -> String {
        let first = firstSentence(for: kind)
        if filesAvailable {
            return first + " The debug log and diagnostic files from that session are ready to send. Nothing is sent unless you choose to."
        }
        return first + " The diagnostic files from that session are no longer available."
    }

    public static func exportFailedText(file: String, folder: String, reason: String) -> String {
        "“\(file)” couldn’t be saved in “\(folder)”. \(sentence(reason)) Try again, or choose another folder."
    }

    /// The system's reason, ending with a period.
    static func sentence(_ reason: String) -> String {
        let trimmed = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "The file could not be written." }
        return trimmed.hasSuffix(".") ? trimmed : trimmed + "."
    }

    /// "CueFlux Diagnostics 2026-12-11.zip"
    public static func zipFileName(on date: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return "CueFlux Diagnostics \(formatter.string(from: date)).zip"
    }
}

/// How one pass through the prompt ended.
public enum RelaunchResolution: Equatable, Sendable {
    case emailed
    case exported
    case notNow
    /// The user quit CueFlux while the prompt was up: counts as Not Now.
    case quit
    /// Mail or a save panel was cancelled.
    case cancelled
    /// An export or save failed.
    case failed

    /// The leftovers from the previous run stop prompting.
    public var clearsMarkers: Bool {
        switch self {
        case .emailed, .exported, .notNow, .quit: return true
        case .cancelled, .failed: return false
        }
    }

    /// The prompt comes back after Mail or a panel was cancelled or failed.
    public var showsPromptAgain: Bool {
        switch self {
        case .cancelled, .failed: return true
        case .emailed, .exported, .notNow, .quit: return false
        }
    }
}

/// What the email and the zip carry: the debug log text plus the previous run's leftover files.
public enum DiagnosticsBundle {
    public static let debugLogName = "debug-log.txt"

    /// Empty when nothing can be sent.
    public static func entries(debugLog: String, previousRunFiles: [URL], date: Date) -> [ZipEntry] {
        var result: [ZipEntry] = []
        if !debugLog.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            result.append(ZipEntry(name: debugLogName, data: Data(debugLog.utf8), modified: date))
        }
        for url in previousRunFiles.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            if let data = try? Data(contentsOf: url) {
                result.append(ZipEntry(name: url.lastPathComponent, data: data, modified: date))
            }
        }
        return result
    }
}
