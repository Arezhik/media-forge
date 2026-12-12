import Foundation

/// Text for exception breadcrumbs. The signal path writes its own fixed bytes (see FatalSignalHandler).
public enum CrashBreadcrumb {
    public static func exceptionText(name: String, reason: String?, symbols: [String], date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        var lines = [
            "Uncaught exception at \(formatter.string(from: date))",
            "Name: \(name)",
            "Reason: \(reason ?? "none")",
            "Stack:",
        ]
        lines.append(contentsOf: symbols)
        return lines.joined(separator: "\n") + "\n"
    }

    /// One log line for an exception AppKit caught and reported without quitting.
    public static func reportedExceptionLine(name: String, reason: String?) -> String {
        "Exception reported: \(name): \(reason ?? "no reason")"
    }

    /// Appends text, creating the file when needed.
    public static func append(_ text: String, to url: URL) {
        let data = Data(text.utf8)
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
    }
}
