import Foundation

/// 1-based file index for one optimize run.
///
/// `beginRun()` clears the previous path. Without that, a new run whose first file
/// is the previous run's last file would not advance, and the footer would lag one file.
public struct OptimizeFileNumbering: Equatable, Sendable {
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

    /// Counts `path` once. Later ticks for the same path leave `index` unchanged.
    public mutating func noteFile(path: String) {
        if currentPath != path {
            index += 1
            currentPath = path
        }
    }

    /// Files finished before the one in progress.
    public var completed: Int { max(index - 1, 0) }

    /// Footer position, at least 1, and never past `total`.
    public func displayIndex(total: Int) -> Int {
        min(max(index, 1), max(total, 1))
    }
}

/// Coalesces ordinary UI refreshes to one per `interval`.
/// Terminal events and user actions ask for `immediate` and refresh now.
public struct RefreshCoalescer: Equatable, Sendable {
    public static let interval: TimeInterval = 0.1

    public enum Decision: Equatable, Sendable {
        case refreshNow
        case alreadyScheduled
        case schedule(delay: TimeInterval)
    }

    private var dirty = false
    private var pending = false

    public init() {}

    public mutating func noteChange(immediate: Bool) -> Decision {
        if immediate {
            dirty = false
            pending = false
            return .refreshNow
        }
        dirty = true
        if pending {
            return .alreadyScheduled
        }
        pending = true
        return .schedule(delay: Self.interval)
    }

    /// The scheduled timer fired. True when a refresh is still needed.
    public mutating func performScheduled() -> Bool {
        pending = false
        let shouldRefresh = dirty
        dirty = false
        return shouldRefresh
    }
}
