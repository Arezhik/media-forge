import Foundation

/// Debug-log and breadcrumb text for runs, exceptions and hangs.
public enum BreadcrumbText {
    public static func exception(name: String, reason: String?, stack: [String], at date: Date) -> String {
        let stamp = ISO8601DateFormatter().string(from: date)
        let head = "Uncaught exception at \(stamp)\nName: \(name)\nReason: \(reason ?? "none")\nStack:\n"
        return head + stack.map { $0 + "\n" }.joined()
    }

    public static func caughtException(name: String, reason: String?) -> String {
        return "Exception reported: \(name): \(reason ?? "no reason")"
    }

    public static func runBegan(files: Int, originals: String, volume: String) -> String {
        return "Run start: \(files) files, originals \(originals), volume \(volume)"
    }

    public static func fileBegan(_ name: String, number: Int, total: Int) -> String {
        return "File start \(number) of \(total): \(name)"
    }

    public static func fileEnded(_ name: String, outcome: String, seconds: Double) -> String {
        return "File end: \(name), \(outcome), " + String(format: "%.1f s", seconds)
    }

    public static let stopAsked = "Run stop requested"

    public static func runStopped(optimized: Int, total: Int) -> String {
        return "Run stopped: \(optimized) of \(total) optimized"
    }

    public static func runFinished(optimized: Int, failed: Int, total: Int) -> String {
        return "Run finished: \(optimized) optimized, \(failed) failed, \(total) total"
    }

    /// `emitted` is counted on the worker queue, `applied` on the main queue.
    /// `memory` is the latest telemetry figure, when the caller has one.
    public static func heartbeat(emitted: Int, applied: Int, refreshes: Int, sinceTick: Double?, mainLag: Double, memory: String? = nil) -> String {
        let tick = sinceTick == nil ? "none" : String(format: "%.1f s", sinceTick!)
        var line = "Heartbeat: emitted \(emitted), applied \(applied), refreshes \(refreshes), since mkclean tick \(tick), main lag " + String(format: "%.2f s", mainLag)
        if let memory {
            line += ", memory \(memory)"
        }
        return line
    }

    /// Appends a line to a breadcrumb file, creating it when missing.
    public static func append(_ text: String, to url: URL) {
        let bytes = Data(text.utf8)
        if let handle = FileHandle(forWritingAtPath: url.path) {
            handle.seekToEndOfFile()
            handle.write(bytes)
            handle.closeFile()
            return
        }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: nil)
        try? bytes.write(to: url)
    }
}

/// Run counters shared by the worker queue and the main queue.
public final class RunEventTally: @unchecked Sendable {
    private let lock = NSLock()
    private var counts = (emitted: 0, applied: 0, refreshes: 0)
    private var lastTick: Date?

    public init() {}

    public func reset() {
        lock.lock()
        counts = (0, 0, 0)
        lastTick = nil
        lock.unlock()
    }

    public func noteEmitted(isProgress: Bool, at date: Date = Date()) {
        lock.lock()
        counts.emitted += 1
        if isProgress { lastTick = date }
        lock.unlock()
    }

    public func noteApplied() {
        lock.lock()
        counts.applied += 1
        lock.unlock()
    }

    public func noteRefresh() {
        lock.lock()
        counts.refreshes += 1
        lock.unlock()
    }

    public func heartbeat(mainLag: Double, now: Date = Date(), memory: String? = nil) -> String {
        lock.lock()
        defer { lock.unlock() }
        let since = lastTick.map { now.timeIntervalSince($0) }
        return BreadcrumbText.heartbeat(
            emitted: counts.emitted,
            applied: counts.applied,
            refreshes: counts.refreshes,
            sinceTick: since,
            mainLag: mainLag,
            memory: memory
        )
    }
}
