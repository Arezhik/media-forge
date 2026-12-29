import CueFluxCore
import Foundation

/// Sort key that uses `localizedStandardCompare`, which is what the table promises.
struct StandardSortText: Comparable {
    var value: String

    static func == (lhs: StandardSortText, rhs: StandardSortText) -> Bool {
        lhs.value.localizedStandardCompare(rhs.value) == .orderedSame
    }

    static func < (lhs: StandardSortText, rhs: StandardSortText) -> Bool {
        lhs.value.localizedStandardCompare(rhs.value) == .orderedAscending
    }
}

/// One column of the file table. Compares the two rows directly.
///
/// A key-path sort comparator stores a `KeyPath`, and `KeyPath` is not `Sendable`,
/// so it fails Swift 6 strict concurrency. `ScanSortColumn` is `Equatable` but not
/// `Hashable`, so equality and hashing go through the column's raw value.
struct ScanRowComparator: SortComparator, Hashable, Sendable {
    typealias Compared = ScanRow

    var column: ScanSortColumn
    var order: SortOrder

    init(column: ScanSortColumn, order: SortOrder = .forward) {
        self.column = column
        self.order = order
    }

    func compare(_ lhs: ScanRow, _ rhs: ScanRow) -> ComparisonResult {
        let forward = Self.forward(lhs, rhs, column: column)
        if order == .forward || forward == .orderedSame {
            return forward
        }
        return forward == .orderedAscending ? .orderedDescending : .orderedAscending
    }

    static func == (lhs: ScanRowComparator, rhs: ScanRowComparator) -> Bool {
        lhs.column == rhs.column && lhs.order == rhs.order
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(column.rawValue)
        hasher.combine(order)
    }

    private static func forward(_ lhs: ScanRow, _ rhs: ScanRow, column: ScanSortColumn) -> ComparisonResult {
        switch column {
        case .name:
            return ordered(lhs.nameKey, rhs.nameKey)
        case .folder:
            return ordered(lhs.folderKey, rhs.folderKey)
        case .size:
            return ordered(lhs.sizeKey, rhs.sizeKey)
        case .cues:
            return ordered(lhs.cuesKey, rhs.cuesKey)
        }
    }

    private static func ordered<T: Comparable>(_ lhs: T, _ rhs: T) -> ComparisonResult {
        if lhs < rhs { return .orderedAscending }
        if rhs < lhs { return .orderedDescending }
        return .orderedSame
    }
}

/// One table row. The key properties exist so each column compares the same fields as before.
struct ScanRow: Identifiable {
    var file: ScannedFile

    var id: String { file.id }
    var nameKey: StandardSortText { StandardSortText(value: file.name) }
    var folderKey: StandardSortText { StandardSortText(value: file.relativeFolder) }
    var sizeKey: Int64 { file.size }
    var cuesKey: Int { file.status.severityRank }

    static func comparator(column: ScanSortColumn, ascending: Bool) -> ScanRowComparator {
        ScanRowComparator(column: column, order: ascending ? .forward : .reverse)
    }

    /// Names the column a comparator sorts. The first comparator wins, matching the table's primary sort.
    static func column(in order: [ScanRowComparator]) -> (ScanSortColumn, Bool)? {
        guard let first = order.first else { return nil }
        return (first.column, first.order == .forward)
    }
}
