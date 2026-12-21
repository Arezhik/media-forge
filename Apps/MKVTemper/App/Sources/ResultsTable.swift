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

    var body: some View {
        if showsVerification {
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
            TableColumn("Verification") { row in
                Text(ScanRouteDisplay.verification)
                    .foregroundStyle(.secondary)
            }
            .width(min: 126, ideal: 126)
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
        }
        .width(min: 200, ideal: 320)
    }

    private var statusColumn: some TableColumnContent<ScanModel.ScanRow, Never> {
        TableColumn("Status") { row in
            StatusBadge(badge: row.badge)
        }
        .width(min: 104, ideal: 112)
    }

    private var countsColumn: some TableColumnContent<ScanModel.ScanRow, Never> {
        TableColumn("ERR / WRN") { row in
            Text("\(row.errorCount) ERR · \(row.warningCount) WRN")
                .monospacedDigit()
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .width(min: 92, ideal: 104)
    }

    private var routeColumn: some TableColumnContent<ScanModel.ScanRow, Never> {
        TableColumn("Repair Route") { row in
            Text(ScanRouteDisplay.label(for: row.recommendedRoute))
                .font(.system(.body, design: .monospaced))
                .lineLimit(1)
        }
        .width(min: 128, ideal: 132)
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
