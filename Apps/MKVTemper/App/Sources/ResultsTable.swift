import MediaUI
import MKVTemperCore
import SwiftUI

enum ScanPathDisplay {
    static func fileName(for row: ScanModel.ScanRow) -> String {
        row.url.lastPathComponent
    }

    static func relativeFolder(for row: ScanModel.ScanRow) -> String {
        let display = row.displayPath
        let name = fileName(for: row)
        let parent: String
        if display.isEmpty || display == name {
            parent = ""
        } else {
            parent = (display as NSString).deletingLastPathComponent
        }
        if parent.isEmpty || parent == "." {
            return ""
        }
        return parent.hasSuffix("/") ? parent : parent + "/"
    }
}

enum ScanRouteDisplay {
    /// Fix Mode has not run. Scan Mode leaves verification pending.
    static let verification = "Pending"

    static func label(for route: String) -> String {
        switch route {
        case RepairRoute.mkclean.rawValue:
            return "mkclean"
        case RepairRoute.mkvmergeThenMkclean.rawValue:
            return "mkvmerge → mkclean"
        case RepairRoute.manual.rawValue:
            return "Manual"
        case RepairRoute.ignore.rawValue:
            return "None"
        default:
            return route
        }
    }
}

/// Queue table. The Verification column is omitted below a 960 pt window.
@MainActor
struct ResultsTable: View {
    var rows: [ScanModel.ScanRow]
    @Binding var selection: Set<ScanModel.ScanRow.ID>
    var showsVerification: Bool
    var isFixMode: Bool = false
    var checkedIDs: Set<UUID> = []
    var isFixing: Bool = false
    var allEligibleChecked: Bool = false
    var someEligibleChecked: Bool = false
    var isRowEligible: (ScanModel.ScanRow) -> Bool = { _ in false }
    var onToggleCheck: (UUID) -> Void = { _ in }
    var onToggleSelectAll: () -> Void = {}

    var body: some View {
        table
            .overlay(alignment: .topLeading) {
                if isFixMode {
                    selectAllCheckbox
                }
            }
    }

    @ViewBuilder
    private var table: some View {
        if isFixMode && showsVerification {
            Table(rows, selection: $selection) {
                checkColumn
                fileColumn
                statusColumn
                countsColumn
                routeColumn
                verificationColumn
            }
            .alternatingRowBackgrounds(.enabled)
            .accessibilityIdentifier("mkvtemper.queue.table")
        } else if isFixMode {
            Table(rows, selection: $selection) {
                checkColumn
                fileColumn
                statusColumn
                countsColumn
                routeColumn
            }
            .alternatingRowBackgrounds(.enabled)
            .accessibilityIdentifier("mkvtemper.queue.table")
        } else if showsVerification {
            wideTable
        } else {
            compactTable
        }
    }

    private var wideTable: some View {
        Table(rows, selection: $selection) {
            fileColumn
            statusColumn
            countsColumn
            routeColumn
            verificationColumn
        }
        .alternatingRowBackgrounds(.enabled)
        .accessibilityIdentifier("mkvtemper.queue.table")
    }

    private var compactTable: some View {
        Table(rows, selection: $selection) {
            fileColumn
            statusColumn
            countsColumn
            routeColumn
        }
        .alternatingRowBackgrounds(.enabled)
        .accessibilityIdentifier("mkvtemper.queue.table")
    }

    private var checkColumn: some TableColumnContent<ScanModel.ScanRow, Never> {
        TableColumn(Text("")) { row in
            checkButton(for: row)
        }
        .width(min: 26, ideal: 26, max: 26)
    }

    private var fileColumn: some TableColumnContent<ScanModel.ScanRow, Never> {
        TableColumn("File") { row in
            VStack(alignment: .leading, spacing: 1) {
                Text(ScanPathDisplay.fileName(for: row))
                    .lineLimit(1)
                let folder = ScanPathDisplay.relativeFolder(for: row)
                if !folder.isEmpty {
                    Text(folder)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .opacity(rowOpacity(row))
        }
        .width(min: 200, ideal: 320)
    }

    private var statusColumn: some TableColumnContent<ScanModel.ScanRow, Never> {
        TableColumn("Status") { row in
            Group {
                if isFixMode {
                    FixStatusPill(status: row.fixStatus)
                } else {
                    StatusBadge(badge: row.badge)
                }
            }
            .opacity(rowOpacity(row))
        }
        .width(min: 104, ideal: 112)
    }

    private var countsColumn: some TableColumnContent<ScanModel.ScanRow, Never> {
        TableColumn("ERR / WRN") { row in
            Text("\(row.errorCount) ERR · \(row.warningCount) WRN")
                .monospacedDigit()
                .frame(maxWidth: .infinity, alignment: .trailing)
                .opacity(rowOpacity(row))
        }
        .width(min: 92, ideal: 104)
    }

    private var routeColumn: some TableColumnContent<ScanModel.ScanRow, Never> {
        TableColumn("Repair Route") { row in
            Text(ScanRouteDisplay.label(for: row.recommendedRoute))
                .font(.system(.body, design: .monospaced))
                .lineLimit(1)
                .opacity(rowOpacity(row))
        }
        .width(min: 128, ideal: 132)
    }

    private var verificationColumn: some TableColumnContent<ScanModel.ScanRow, Never> {
        TableColumn("Verification") { row in
            if isFixMode {
                Text(row.verificationText)
                    .monospacedDigit()
                    .foregroundStyle(FixStatusPill.verificationTint(for: row.fixStatus))
                    .opacity(rowOpacity(row))
            } else {
                Text(ScanRouteDisplay.verification)
                    .foregroundStyle(.secondary)
            }
        }
        .width(min: 126, ideal: 126)
    }

    private var selectAllCheckbox: some View {
        Button {
            onToggleSelectAll()
        } label: {
            Image(systemName: selectAllSymbol)
                .frame(width: 16, height: 16)
        }
        .buttonStyle(.plain)
        .disabled(isFixing)
        .frame(width: 26, height: 24)
        .accessibilityIdentifier("mkvtemper.queue.selectAll")
        .accessibilityLabel("Select All")
    }

    private var selectAllSymbol: String {
        if allEligibleChecked {
            return "checkmark.square.fill"
        }
        if someEligibleChecked {
            return "minus.square.fill"
        }
        return "square"
    }

    private func checkButton(for row: ScanModel.ScanRow) -> some View {
        let checked = checkedIDs.contains(row.id)
        return Button {
            onToggleCheck(row.id)
        } label: {
            Image(systemName: checked ? "checkmark.square.fill" : "square")
        }
        .buttonStyle(.plain)
        .disabled(isFixing || !isRowEligible(row))
        .accessibilityLabel(checked ? "Deselect file" : "Select file")
    }

    private func rowOpacity(_ row: ScanModel.ScanRow) -> Double {
        guard isFixMode else { return 1 }
        switch row.fixStatus {
        case .missing:
            return 0.55
        default:
            return 1
        }
    }
}

struct StatusBadge: View {
    var badge: ScanBadge

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(badge.displayLabel)
                .lineLimit(1)
        }
    }

    private var symbol: String {
        switch badge {
        case .valid:
            return "checkmark.circle.fill"
        case .warnings:
            return "exclamationmark.triangle.fill"
        case .errors, .failed:
            return "xmark.octagon.fill"
        }
    }

    private var tint: Color {
        switch badge {
        case .valid:
            return .green
        case .warnings:
            return WarningOrange.color
        case .errors, .failed:
            return .red
        }
    }
}

struct FixStatusPill: View {
    var status: FixRowStatus

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: Self.symbol(for: status))
                .foregroundStyle(Self.tint(for: status))
                .accessibilityHidden(true)
            Text(status.displayTitle)
                .lineLimit(1)
                .foregroundStyle(Self.tint(for: status))
        }
        .accessibilityElement(children: .combine)
    }

    static func verificationTint(for status: FixRowStatus) -> Color {
        switch status {
        case .repaired:
            return .green
        case .repairing, .revalidating:
            return .blue
        case .unresolved, .failed:
            return .red
        case .stale:
            return .orange
        case .ready, .missing, .cancelled:
            return .secondary
        }
    }

    private static func symbol(for status: FixRowStatus) -> String {
        switch status {
        case .ready:
            return "circle"
        case .stale:
            return "clock.arrow.circlepath"
        case .missing:
            return "questionmark.folder.fill"
        case .repairing:
            return "wrench.and.screwdriver"
        case .revalidating:
            return "arrow.trianglehead.2.clockwise"
        case .repaired:
            return "checkmark.seal.fill"
        case .unresolved:
            return "xmark.shield.fill"
        case .cancelled:
            return "stop.circle"
        case .failed:
            return "xmark.octagon.fill"
        }
    }

    private static func tint(for status: FixRowStatus) -> Color {
        switch status {
        case .ready:
            return .secondary
        case .stale:
            return .orange
        case .missing:
            return .secondary
        case .repairing:
            return .blue
        case .revalidating:
            return .blue
        case .repaired:
            return .green
        case .unresolved:
            return .red
        case .cancelled:
            return .secondary
        case .failed:
            return .red
        }
    }
}
