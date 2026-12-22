import Foundation

/// One row in the scan results. Selection for Phase 2 lives in `ScanSelection`, not in the row.
public struct ScannedFile: Equatable, Sendable, Identifiable {
    public var url: URL
    public var name: String
    public var relativeFolder: String
    public var size: Int64
    public var status: CuesStatus

    public init(url: URL, name: String, relativeFolder: String, size: Int64, status: CuesStatus) {
        self.url = url
        self.name = name
        self.relativeFolder = relativeFolder
        self.size = size
        self.status = status
    }

    /// Native UTF-8 identity. `URL.path` can be a bridged `NSString`, which makes set lookups slow.
    public var id: String { nativePathKey(url.path) }

    public var isOptimizable: Bool { status.isOptimizable }

    public var isFlagged: Bool { status.isFlagged }

    /// End, Missing, and Corrupt start checked. Front and Unreadable do not.
    public var startsChecked: Bool { status.startsChecked }
}

public enum HeaderCheckState: Equatable, Sendable {
    case checked, unchecked, mixed
}

/// Copies `path` into native Swift UTF-8 storage.
/// Bridged `NSString` keys make `Set` and `Dictionary` use ICU `_slowCompare`.
public func nativePathKey(_ path: String) -> String {
    String(decoding: Array(path.utf8), as: UTF8.self)
}

/// Checked paths for a later optimize pass. Phase 1 does not show this in the window.
/// Summary counters stay in step with `isChecked` and are updated as rows change, not on each refresh.
public struct ScanSelection: Equatable, Sendable {
    public private(set) var checkedPaths: Set<String>
    public private(set) var checkedBytes: Int64
    public private(set) var optimizableCount: Int
    public private(set) var unreadableCount: Int
    public private(set) var flaggedCount: Int

    private var facts: [String: RowFacts]
    private var uncheckedOptimizableCount: Int

    private struct RowFacts: Equatable, Sendable {
        var size: Int64
        var optimizable: Bool
        var unreadable: Bool
        var flagged: Bool
    }

    public init(checkedPaths: Set<String> = []) {
        self.checkedPaths = Set(checkedPaths.map(nativePathKey))
        checkedBytes = 0
        optimizableCount = 0
        unreadableCount = 0
        flaggedCount = 0
        uncheckedOptimizableCount = 0
        facts = [:]
    }

    public init(files: [ScannedFile]) {
        self.init()
        for file in files {
            let key = remember(file)
            if file.startsChecked {
                adjustCheck(key: key, checked: true, size: file.size, optimizable: file.isOptimizable)
            }
        }
    }

    public func isChecked(_ file: ScannedFile) -> Bool {
        checkedPaths.contains(file.id)
    }

    public var checkedCount: Int { checkedPaths.count }

    /// True when Select All Optimizable has work to do.
    public var hasUncheckedOptimizable: Bool { uncheckedOptimizableCount > 0 }

    public mutating func selectAllOptimizable(_ files: [ScannedFile]) {
        for file in files where file.isOptimizable {
            let key = nativePathKey(file.url.path)
            if var fact = facts[key] {
                fact.size = file.size
                facts[key] = fact
            } else {
                _ = remember(file)
            }
            adjustCheck(key: key, checked: true, size: file.size, optimizable: true)
        }
    }

    public mutating func deselectAll() {
        checkedPaths.removeAll()
        checkedBytes = 0
        uncheckedOptimizableCount = optimizableCount
    }

    /// Nil when no file is optimizable (the header stays disabled).
    public func headerState(_ files: [ScannedFile]) -> HeaderCheckState? {
        var optimizable = 0
        var checked = 0
        for file in files where file.isOptimizable {
            optimizable += 1
            if isChecked(file) { checked += 1 }
        }
        guard optimizable > 0 else { return nil }
        if checked == optimizable { return .checked }
        if checked == 0 { return .unchecked }
        return .mixed
    }

    /// Checked clears every row. Unchecked or mixed checks every optimizable row. Disabled is a no-op.
    public mutating func headerClick(_ files: [ScannedFile]) {
        switch headerState(files) {
        case .checked:
            deselectAll()
        case .unchecked, .mixed:
            selectAllOptimizable(files)
        case nil:
            return
        }
    }

    public mutating func setChecked(path: String, _ checked: Bool) {
        let key = nativePathKey(path)
        let fact = facts[key]
        adjustCheck(key: key, checked: checked, size: fact?.size ?? 0, optimizable: fact?.optimizable ?? false)
    }

    public mutating func setChecked(_ file: ScannedFile, _ checked: Bool) {
        let key = nativePathKey(file.url.path)
        if var fact = facts[key] {
            fact.size = file.size
            facts[key] = fact
        } else {
            _ = remember(file)
        }
        adjustCheck(key: key, checked: checked, size: file.size, optimizable: file.isOptimizable)
    }

    /// Rescan rule (§4.2). A known optimizable path keeps its check. A new optimizable path starts checked.
    /// Front and Unreadable are removed.
    /// `knownPaths` and `previouslyChecked` must already use `nativePathKey` when the caller built them.
    public mutating func applyArriving(
        _ file: ScannedFile,
        knownPaths: Set<String>,
        previouslyChecked: Set<String>
    ) {
        let key = remember(file)
        guard file.isOptimizable else {
            adjustCheck(key: key, checked: false, size: file.size, optimizable: false)
            return
        }
        let checked = knownPaths.contains(key) ? previouslyChecked.contains(key) : true
        adjustCheck(key: key, checked: checked, size: file.size, optimizable: true)
    }

    public mutating func noteOptimized(path: String) {
        let key = nativePathKey(path)
        guard var fact = facts[key] else {
            checkedPaths.remove(key)
            return
        }
        if fact.optimizable {
            optimizableCount -= 1
            if !checkedPaths.contains(key) {
                uncheckedOptimizableCount -= 1
            }
            fact.optimizable = false
        }
        if fact.flagged {
            flaggedCount -= 1
            fact.flagged = false
        }
        let size = fact.size
        facts[key] = fact
        if checkedPaths.remove(key) != nil {
            checkedBytes -= size
        }
    }

    /// Space on the highlighted rows. Disabled rows are ignored. If any eligible row is unchecked, check them all.
    public mutating func toggleHighlighted(_ files: [ScannedFile]) {
        let eligible = files.filter(\.isOptimizable)
        guard !eligible.isEmpty else { return }
        let check = eligible.contains { !isChecked($0) }
        for file in eligible {
            setChecked(file, check)
        }
    }

    @discardableResult
    private mutating func remember(_ file: ScannedFile) -> String {
        let key = file.id
        if facts[key] != nil { return key }
        let unreadable: Bool
        if case .unreadable = file.status {
            unreadable = true
        } else {
            unreadable = false
        }
        facts[key] = RowFacts(
            size: file.size,
            optimizable: file.isOptimizable,
            unreadable: unreadable,
            flagged: file.isFlagged
        )
        if file.isOptimizable {
            optimizableCount += 1
            uncheckedOptimizableCount += 1
        }
        if unreadable { unreadableCount += 1 }
        if file.isFlagged { flaggedCount += 1 }
        return key
    }

    private mutating func adjustCheck(key: String, checked: Bool, size: Int64, optimizable: Bool) {
        if checked {
            if checkedPaths.insert(key).inserted {
                checkedBytes += size
                if optimizable { uncheckedOptimizableCount -= 1 }
            }
        } else if checkedPaths.remove(key) != nil {
            checkedBytes -= size
            if optimizable { uncheckedOptimizableCount += 1 }
        }
    }
}

/// Groups per-file scan arrivals and progress into one refresh per gate interval.
/// A terminal event publishes immediately and drops any trailing refresh.
public struct ScanRefreshCoalescer: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case incremental
        case terminal
    }

    public enum Decision: Equatable, Sendable {
        case publish
        case schedule(after: TimeInterval)
        case skip
    }

    private var gate: ProgressRefreshGate
    private var pending: Bool

    public init(interval: TimeInterval = 0.1) {
        gate = ProgressRefreshGate(interval: interval)
        pending = false
    }

    public mutating func receive(_ kind: Kind, at now: Date) -> Decision {
        switch kind {
        case .incremental:
            switch gate.offer(at: now, force: false) {
            case .apply:
                pending = false
                return .publish
            case .wait:
                pending = true
                return .skip
            case let .schedule(after):
                pending = true
                return .schedule(after: after)
            }
        case .terminal:
            pending = false
            gate.reset()
            return .publish
        }
    }

    /// The scheduled trailing refresh ran.
    public mutating func flushed(at now: Date) -> Decision {
        gate.flushed(at: now)
        guard pending else { return .skip }
        pending = false
        return .publish
    }

    /// An immediate publish just happened. Later incremental events coalesce from `now`.
    public mutating func noteImmediatePublish(at now: Date) {
        pending = false
        gate.flushed(at: now)
    }

    public mutating func cancelPending() {
        pending = false
        gate.reset()
    }
}

public enum ScanSortColumn: String, Equatable, Sendable {
    case name
    case folder
    case size
    case cues
}

public enum ScanList {
    public static func optimizableCount(_ files: [ScannedFile]) -> Int {
        files.reduce(0) { $0 + ($1.isOptimizable ? 1 : 0) }
    }

    public static func unreadableCount(_ files: [ScannedFile]) -> Int {
        files.reduce(0) { count, file in
            if case .unreadable = file.status { return count + 1 }
            return count
        }
    }

    /// `optimizableOnly` keeps End, Missing, and Corrupt. Front and Unreadable stay hidden.
    public static func filtered(_ files: [ScannedFile], optimizableOnly: Bool) -> [ScannedFile] {
        guard optimizableOnly else { return files }
        return files.filter(\.isOptimizable)
    }

    /// Name uses `localizedStandardCompare`. Cues uses severity: Unreadable, Corrupt, Missing, End, Front.
    public static func sorted(_ files: [ScannedFile], column: ScanSortColumn, ascending: Bool) -> [ScannedFile] {
        files.sorted { lhs, rhs in
            let order = compare(lhs, rhs, column: column)
            if order == .orderedSame {
                let name = lhs.name.localizedStandardCompare(rhs.name)
                return ascending ? name == .orderedAscending : name == .orderedDescending
            }
            let favorsLeft = order == .orderedAscending
            return ascending ? favorsLeft : !favorsLeft
        }
    }

    public static func compare(_ lhs: ScannedFile, _ rhs: ScannedFile, column: ScanSortColumn) -> ComparisonResult {
        switch column {
        case .name:
            return lhs.name.localizedStandardCompare(rhs.name)
        case .folder:
            return lhs.relativeFolder.localizedStandardCompare(rhs.relativeFolder)
        case .size:
            if lhs.size < rhs.size { return .orderedAscending }
            if lhs.size > rhs.size { return .orderedDescending }
            return .orderedSame
        case .cues:
            if lhs.status.severityRank < rhs.status.severityRank { return .orderedAscending }
            if lhs.status.severityRank > rhs.status.severityRank { return .orderedDescending }
            return .orderedSame
        }
    }
}

public enum ScanProgressText {
    public static let counting = "Counting files…"

    public static func checking(_ current: Int, of total: Int) -> String {
        "Checking \(current) of \(total)"
    }
}
