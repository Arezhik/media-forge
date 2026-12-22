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

    /// Native UTF-8 path. `URL.path` on macOS 10.14 is often a bridged `NSString`.
    public var pathKey: String { nativePathKey(url.path) }

    public var id: String { pathKey }

    public var isOptimizable: Bool { status.isOptimizable }

    public var isFlagged: Bool { status.isFlagged }

    /// End, Missing, and Corrupt start checked. Front and Unreadable do not.
    public var startsChecked: Bool { status.startsChecked }
}

public enum HeaderCheckState: Equatable, Sendable {
    case checked, unchecked, mixed
}

/// Copies `path` into a native Swift UTF-8 string.
///
/// Bridged `NSString` keys call ICU `_slowCompare` / `_foreignNormalize` on macOS 10.14.
/// Native storage compares UTF-8 bytes, so a cached scan of a thousand files stays responsive.
public func nativePathKey(_ path: String) -> String {
    String(decoding: Array(path.utf8), as: UTF8.self)
}

/// Checked paths for a later optimize pass. Phase 1 does not show this in the window.
public struct ScanSelection: Equatable, Sendable {
    public private(set) var checkedPaths: Set<String>
    public private(set) var checkedBytes: Int64
    public private(set) var optimizableCount: Int
    public private(set) var unreadableCount: Int
    public private(set) var flaggedCount: Int

    private var seen: [String: Seen]
    private var checkedSizes: [String: Int64]

    private struct Seen: Equatable, Sendable {
        var optimizable: Bool
        var unreadable: Bool
        var flagged: Bool
        var size: Int64
    }

    public init(checkedPaths: Set<String> = []) {
        var native: Set<String> = []
        native.reserveCapacity(checkedPaths.count)
        for path in checkedPaths {
            native.insert(nativePathKey(path))
        }
        self.checkedPaths = native
        self.checkedBytes = 0
        self.optimizableCount = 0
        self.unreadableCount = 0
        self.flaggedCount = 0
        self.seen = [:]
        self.checkedSizes = [:]
    }

    public init(files: [ScannedFile]) {
        self.init()
        for file in files {
            see(file)
            if file.startsChecked {
                check(file.pathKey, size: file.size)
            }
        }
    }

    public func isChecked(_ file: ScannedFile) -> Bool {
        checkedPaths.contains(file.pathKey)
    }

    public var checkedCount: Int { checkedPaths.count }

    public mutating func selectAllOptimizable(_ files: [ScannedFile]) {
        for file in files where file.isOptimizable {
            check(file.pathKey, size: file.size)
        }
    }

    public mutating func deselectAll() {
        checkedPaths.removeAll()
        checkedSizes.removeAll()
        checkedBytes = 0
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

    /// `size` is the file's byte size when checking. Omit it to reuse the size recorded as the file arrived.
    public mutating func setChecked(path: String, _ checked: Bool, size: Int64? = nil) {
        let key = nativePathKey(path)
        if checked {
            let resolved = size ?? seen[key]?.size ?? checkedSizes[key] ?? 0
            check(key, size: resolved)
        } else {
            uncheck(key)
        }
    }

    /// Rescan rule (§4.2). A known optimizable path keeps its check. A new optimizable path starts checked.
    /// Front and Unreadable are removed.
    ///
    /// `knownPaths` and `previouslyChecked` must already be native path keys.
    public mutating func applyArriving(
        _ file: ScannedFile,
        knownPaths: Set<String>,
        previouslyChecked: Set<String>
    ) {
        see(file)
        let path = file.pathKey
        guard file.isOptimizable else {
            uncheck(path)
            return
        }
        if knownPaths.contains(path) {
            setChecked(path: path, previouslyChecked.contains(path), size: file.size)
        } else {
            check(path, size: file.size)
        }
    }

    /// The row was optimized and is now Front: drop its check and its optimizable tally.
    public mutating func noteOptimized(path: String) {
        let key = nativePathKey(path)
        if let old = seen[key] {
            let next = Seen(optimizable: false, unreadable: false, flagged: false, size: old.size)
            add(old, delta: -1)
            add(next, delta: 1)
            seen[key] = next
        }
        uncheck(key)
    }

    /// Space on the highlighted rows. Disabled rows are ignored. If any eligible row is unchecked, check them all.
    public mutating func toggleHighlighted(_ files: [ScannedFile]) {
        let eligible = files.filter(\.isOptimizable)
        guard !eligible.isEmpty else { return }
        let turningOn = eligible.contains { !isChecked($0) }
        for file in eligible {
            setChecked(path: file.pathKey, turningOn, size: file.size)
        }
    }

    private mutating func see(_ file: ScannedFile) {
        let key = file.pathKey
        let next = Seen(
            optimizable: file.isOptimizable,
            unreadable: isUnreadable(file.status),
            flagged: file.isFlagged,
            size: file.size
        )
        if let old = seen[key] {
            add(old, delta: -1)
            if checkedPaths.contains(key), old.size != next.size {
                checkedBytes += next.size - old.size
                checkedSizes[key] = next.size
            }
        }
        add(next, delta: 1)
        seen[key] = next
    }

    private mutating func add(_ seen: Seen, delta: Int) {
        if seen.optimizable { optimizableCount += delta }
        if seen.unreadable { unreadableCount += delta }
        if seen.flagged { flaggedCount += delta }
    }

    private func isUnreadable(_ status: CuesStatus) -> Bool {
        if case .unreadable = status { return true }
        return false
    }

    private mutating func check(_ key: String, size: Int64) {
        guard checkedPaths.insert(key).inserted else { return }
        checkedSizes[key] = size
        checkedBytes += size
    }

    private mutating func uncheck(_ key: String) {
        guard checkedPaths.remove(key) != nil else { return }
        let size = checkedSizes.removeValue(forKey: key) ?? 0
        checkedBytes -= size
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
