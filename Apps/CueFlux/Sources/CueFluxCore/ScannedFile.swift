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
}

public enum ScanListFilter: String, Equatable, Sendable, CaseIterable {
    case allFiles
    case needsOptimization
}

public enum ScanSortColumn: String, Equatable, Sendable {
    case name
    case folder
    case size
    case cues
}

public enum ScanList {
    public static func flaggedCount(_ files: [ScannedFile]) -> Int {
        files.reduce(0) { $0 + ($1.isFlagged ? 1 : 0) }
    }

    public static func filtered(_ files: [ScannedFile], filter: ScanListFilter) -> [ScannedFile] {
        switch filter {
        case .allFiles:
            return files
        case .needsOptimization:
            return files.filter(\.isFlagged)
        }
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
