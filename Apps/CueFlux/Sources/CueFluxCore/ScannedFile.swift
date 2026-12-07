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

    public var id: String { url.path }

    public var isOptimizable: Bool { status.isOptimizable }

    public var isFlagged: Bool { status.isFlagged }

    /// End, Missing, and Corrupt start checked. Front and Unreadable do not.
    public var startsChecked: Bool { status.startsChecked }
}

public enum HeaderCheckState: Equatable, Sendable {
    case checked, unchecked, mixed
}

/// Checked paths for a later optimize pass. Phase 1 does not show this in the window.
public struct ScanSelection: Equatable, Sendable {
    public private(set) var checkedPaths: Set<String>

    public init(checkedPaths: Set<String> = []) {
        self.checkedPaths = checkedPaths
    }

    public init(files: [ScannedFile]) {
        checkedPaths = Set(files.filter(\.startsChecked).map(\.url.path))
    }

    public func isChecked(_ file: ScannedFile) -> Bool {
        checkedPaths.contains(file.url.path)
    }

    public var checkedCount: Int { checkedPaths.count }

    public mutating func selectAllOptimizable(_ files: [ScannedFile]) {
        for file in files where file.isOptimizable {
            checkedPaths.insert(file.url.path)
        }
    }

    public mutating func deselectAll() {
        checkedPaths.removeAll()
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
        if checked {
            checkedPaths.insert(path)
        } else {
            checkedPaths.remove(path)
        }
    }

    /// Rescan rule (§4.2). A known optimizable path keeps its check. A new optimizable path starts checked.
    /// Front and Unreadable are removed.
    public mutating func applyArriving(
        _ file: ScannedFile,
        knownPaths: Set<String>,
        previouslyChecked: Set<String>
    ) {
        let path = file.url.path
        guard file.isOptimizable else {
            checkedPaths.remove(path)
            return
        }
        if knownPaths.contains(path) {
            setChecked(path: path, previouslyChecked.contains(path))
        } else {
            checkedPaths.insert(path)
        }
    }

    public mutating func noteOptimized(path: String) {
        checkedPaths.remove(path)
    }

    /// Space on the highlighted rows. Disabled rows are ignored. If any eligible row is unchecked, check them all.
    public mutating func toggleHighlighted(_ files: [ScannedFile]) {
        let eligible = files.filter(\.isOptimizable)
        guard !eligible.isEmpty else { return }
        let check = eligible.contains { !isChecked($0) }
        for file in eligible {
            setChecked(path: file.url.path, check)
        }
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
