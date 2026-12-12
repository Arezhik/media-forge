import Foundation

/// Debug log lines for an optimize run, so a stuck or failing run leaves evidence.
public enum RunBreadcrumbs {
    public static func runStart(fileCount: Int, originals: String, volumeKind: String) -> String {
        "Run start: \(fileCount) files, originals \(originals), volume \(volumeKind)"
    }

    public static func fileStart(_ name: String, index: Int, of total: Int) -> String {
        "File start \(index) of \(total): \(name)"
    }

    public static func fileEnd(_ name: String, result: String, seconds: Double) -> String {
        "File end: \(name), \(result), \(String(format: "%.1f", seconds)) s"
    }

    public static let stopRequested = "Run stop requested"

    public static func stopped(optimized: Int, total: Int) -> String {
        "Run stopped: \(optimized) of \(total) optimized"
    }

    public static func finished(optimized: Int, failed: Int, total: Int) -> String {
        "Run finished: \(optimized) optimized, \(failed) failed, \(total) total"
    }

    /// `emitted` counts events the worker produced, `applied` counts events the main side applied.
    /// A growing gap is a UI backlog; no growth in `emitted` is a blocked worker.
    public static func heartbeat(emitted: Int, applied: Int, refreshes: Int, secondsSinceTick: Double?, mainLag: Double) -> String {
        let tick = secondsSinceTick.map { String(format: "%.1f s", $0) } ?? "none"
        return "Heartbeat: emitted \(emitted), applied \(applied), refreshes \(refreshes), since mkclean tick \(tick), main lag \(String(format: "%.2f s", mainLag))"
    }
}
