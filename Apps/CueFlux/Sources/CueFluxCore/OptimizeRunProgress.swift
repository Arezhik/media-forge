import Foundation

/// Numbers the files of one optimize run: 1, 2, 3. A new run starts again at 0, even when its first file is the same path as the last run's.
public struct OptimizeFileCounter: Equatable, Sendable {
    public private(set) var index: Int
    public private(set) var currentPath: String?

    public init() {
        index = 0
        currentPath = nil
    }

    public mutating func beginRun() {
        index = 0
        currentPath = nil
    }

    /// Returns the 1-based number of `path`. The number moves up only when the path differs from the current one.
    @discardableResult
    public mutating func note(path: String) -> Int {
        if currentPath != path {
            index += 1
            currentPath = path
        }
        return index
    }
}

/// Decides when a burst of progress updates is shown: at most one apply per `interval`, plus one trailing apply.
public struct ProgressRefreshGate: Equatable, Sendable {
    public enum Verdict: Equatable, Sendable {
        case apply
        case schedule(after: TimeInterval)
        case wait
    }

    public let interval: TimeInterval
    private var lastApplied: Date?
    private var flushScheduled: Bool

    public init(interval: TimeInterval = 0.1) {
        self.interval = interval
        lastApplied = nil
        flushScheduled = false
    }

    /// `force` applies immediately (a new file or a state change).
    public mutating func offer(at now: Date, force: Bool = false) -> Verdict {
        if force || lastApplied == nil || now.timeIntervalSince(lastApplied ?? now) >= interval {
            lastApplied = now
            flushScheduled = false
            return .apply
        }
        if flushScheduled { return .wait }
        flushScheduled = true
        return .schedule(after: max(interval - now.timeIntervalSince(lastApplied ?? now), 0))
    }

    /// The scheduled trailing apply ran.
    public mutating func flushed(at now: Date) {
        lastApplied = now
        flushScheduled = false
    }

    public mutating func reset() {
        lastApplied = nil
        flushScheduled = false
    }
}
