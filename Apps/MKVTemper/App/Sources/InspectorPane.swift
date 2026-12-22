import AppKit
import MediaUI
import SwiftUI

/// Trailing diagnostic inspector. Shows verification when the table column is hidden.
@MainActor
struct InspectorPane: View {
    var row: ScanModel.ScanRow?
    var showsVerification: Bool
    var isFixMode: Bool = false
    var unresolvedCount: Int = 0
    var onExportUnresolved: (() -> Void)? = nil
    @State private var rawExpanded = false

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if let row {
                    details(row)
                } else {
                    ContentUnavailableView(
                        "No File Selected",
                        systemImage: "doc.text.magnifyingglass",
                        description: Text("Select a file in the queue to inspect diagnostics and repair routes.")
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            if isFixMode && unresolvedCount > 0 {
                Divider()
                unresolvedFooter
            }
        }
    }

    private var unresolvedFooter: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                onExportUnresolved?()
            } label: {
                Text("Export Unresolved Items (\(unresolvedCount))…")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("mkvtemper.inspector.exportUnresolved")
            Text("Source untouched · Temp file discarded")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func details(_ row: ScanModel.ScanRow) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header(row)
                diagnostics(row)
                rawLog(row)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func header(_ row: ScanModel.ScanRow) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(ScanPathDisplay.fileName(for: row))
                .font(.headline)
                .textSelection(.enabled)
            let folder = ScanPathDisplay.relativeFolder(for: row)
            Text(folder.isEmpty ? row.displayPath : folder)
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            Text("\(byteCount(row.fileSizeBytes)) · \(timestamp(row.modifiedAt))")
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            if isFixMode {
                FixStatusPill(status: row.fixStatus)
            } else {
                StatusBadge(badge: row.badge)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Repair Route")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(ScanRouteDisplay.label(for: row.recommendedRoute))
                    .font(.system(.body, design: .monospaced))
            }
            if isFixMode {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Verification")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(row.verificationText)
                        .monospacedDigit()
                        .foregroundStyle(FixStatusPill.verificationTint(for: row.fixStatus))
                }
                if let output = row.fixOutputPath, !output.isEmpty {
                    Text("Output: \(output)")
                        .font(.callout)
                        .textSelection(.enabled)
                }
            } else if showsVerification {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Verification")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(ScanRouteDisplay.verification)
                }
            }
        }
    }

    private func diagnostics(_ row: ScanModel.ScanRow) -> some View {
        let groups = DiagnosticGrouping.groups(from: row.diagnostics)
        return VStack(alignment: .leading, spacing: 10) {
            Text("Grouped Diagnostics")
                .font(.headline)
            if groups.isEmpty {
                Text("No diagnostics.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(groups) { group in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text("\(group.code) ×\(group.count)")
                                .font(.caption.monospaced())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.secondary.opacity(0.15), in: Capsule())
                            Text(group.severityLabel)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(group.severity == "error" ? Color.red : WarningOrange.color)
                        }
                        Text(group.title)
                            .font(.body)
                        if !group.meaning.isEmpty {
                            Text(group.meaning)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mkvtemper.inspector.diagnostics")
    }

    @ViewBuilder
    private func rawLog(_ row: ScanModel.ScanRow) -> some View {
        if isFixMode && !row.fixRawLog.isEmpty {
            repairLog(row.fixRawLog)
        } else {
            scanRawLog(row.rawOutput)
        }
    }

    private func repairLog(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            DisclosureGroup(isExpanded: $rawExpanded) {
                Text(text)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } label: {
                Text("Step 3 Verification / Repair Log")
                    .font(.headline)
            }
            Button("Copy") {
                copy(text)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mkvtemper.inspector.rawLog")
    }

    private func scanRawLog(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            DisclosureGroup(isExpanded: $rawExpanded) {
                Text(text.isEmpty ? " " : text)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } label: {
                Text("Raw CLI Output")
                    .font(.headline)
            }
            Button("Copy") {
                copy(text)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mkvtemper.inspector.rawLog")
    }

    private func copy(_ text: String) {
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(text, forType: .string)
    }

    private func byteCount(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private func timestamp(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .shortened)
    }
}

struct DiagnosticGroup: Identifiable {
    let code: String
    let count: Int
    let severity: String
    let title: String
    let meaning: String

    var id: String { code }

    var severityLabel: String {
        switch severity {
        case "error":
            return "Error"
        case "warning":
            return "Warning"
        default:
            return severity.capitalized
        }
    }
}

enum DiagnosticGrouping {
    static func groups(from diagnostics: [ScanModel.Diagnostic]) -> [DiagnosticGroup] {
        var order: [String] = []
        var buckets: [String: DiagnosticGroup] = [:]
        for item in diagnostics {
            if var existing = buckets[item.code] {
                existing = DiagnosticGroup(
                    code: existing.code,
                    count: existing.count + 1,
                    severity: existing.severity,
                    title: existing.title,
                    meaning: existing.meaning
                )
                buckets[item.code] = existing
            } else {
                order.append(item.code)
                let title = item.title.isEmpty ? item.message : item.title
                buckets[item.code] = DiagnosticGroup(
                    code: item.code,
                    count: 1,
                    severity: item.severity,
                    title: title,
                    meaning: item.meaning
                )
            }
        }
        return order.compactMap { buckets[$0] }
    }
}
