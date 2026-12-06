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

/// One table row. The key properties exist so SwiftUI can sort each column.
struct ScanRow: Identifiable {
    var file: ScannedFile

    var id: String { file.id }
    var nameKey: StandardSortText { StandardSortText(value: file.name) }
    var folderKey: StandardSortText { StandardSortText(value: file.relativeFolder) }
    var sizeKey: Int64 { file.size }
    var cuesKey: Int { file.status.severityRank }

    static func comparator(column: ScanSortColumn, ascending: Bool) -> KeyPathComparator<ScanRow> {
        let order: SortOrder = ascending ? .forward : .reverse
        switch column {
        case .name:
            return KeyPathComparator(\.nameKey, order: order)
        case .folder:
            return KeyPathComparator(\.folderKey, order: order)
        case .size:
            return KeyPathComparator(\.sizeKey, order: order)
        case .cues:
            return KeyPathComparator(\.cuesKey, order: order)
        }
    }

    /// Names the column a comparator sorts. The four probes order differently for every
    /// column and direction, because `KeyPathComparator` does not expose its key path.
    static func column(in order: [KeyPathComparator<ScanRow>]) -> (ScanSortColumn, Bool)? {
        guard let first = order.first else { return nil }
        let probes = Self.probes
        let names = probes.sorted(using: [first]).map(\.file.name).joined()
        return signatures[names]
    }

    /// a/b/1/missing, b/d/3/unreadable, c/a/4/end, d/c/2/front.
    /// Those values make all eight sort orders a unique name sequence.
    private static let probes: [ScanRow] = [
        ScanRow(file: sample(name: "a", folder: "b", size: 1, status: .missing)),
        ScanRow(file: sample(name: "b", folder: "d", size: 3, status: .unreadable(.notEBML))),
        ScanRow(file: sample(name: "c", folder: "a", size: 4, status: .end)),
        ScanRow(file: sample(name: "d", folder: "c", size: 2, status: .front)),
    ]

    private static let signatures: [String: (ScanSortColumn, Bool)] = [
        "abcd": (.name, true),
        "dcba": (.name, false),
        "cadb": (.folder, true),
        "bdac": (.folder, false),
        "adbc": (.size, true),
        "cbda": (.size, false),
        "bacd": (.cues, true),
        "dcab": (.cues, false),
    ]

    private static func sample(name: String, folder: String, size: Int64, status: CuesStatus) -> ScannedFile {
        ScannedFile(
            url: URL(fileURLWithPath: "/\(name).mkv"),
            name: name,
            relativeFolder: folder,
            size: size,
            status: status
        )
    }
}
