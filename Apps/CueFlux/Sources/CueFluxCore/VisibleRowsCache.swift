import Foundation

/// Holds one computed list until an input changes. Not thread-safe: read and invalidate it from one queue (the main thread).
public struct VisibleRowsCache<Row> {
    private var cached: [Row]?
    public private(set) var computeCount = 0

    public init() {}

    /// Returns the cached rows, or runs `compute` once and keeps the result.
    public mutating func rows(compute: () -> [Row]) -> [Row] {
        if let cached = cached { return cached }
        let fresh = compute()
        cached = fresh
        computeCount += 1
        return fresh
    }

    /// Drops the cached rows. The next `rows(compute:)` runs `compute` again.
    public mutating func invalidate() {
        cached = nil
    }
}
