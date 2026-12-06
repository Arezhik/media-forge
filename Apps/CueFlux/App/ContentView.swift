import AppKit
import CueFluxCore
import MediaUI
import SwiftUI

/// Toolbar, optional warning banner, the file table or an empty state, and a 30 pt footer.
/// Phase 1 has no checkbox column, no Optimize item, and no drops.
struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @State private var selection: Set<ScanRow.ID> = []

    var body: some View {
        VStack(spacing: 0) {
            if let banner = model.banner {
                ScanBanner(text: banner)
            }
            Group {
                if model.folder == nil {
                    emptyState
                } else if model.showsTable {
                    resultsTable
                } else {
                    readyState
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            FooterBar(model: model)
        }
        .frame(minWidth: 680, maxWidth: .infinity, minHeight: 420, maxHeight: .infinity)
        .toolbar { toolbar }
        .navigationTitle(model.windowTitle)
        .navigationSubtitle(model.windowSubtitle)
        .uiTestWindowID(UITestingLaunch.mainWindowID)
        .onChange(of: selection) { _, ids in
            Task { @MainActor in model.setSelection(ids) }
        }
        .onChange(of: model.sortOrder) { _, order in
            model.persistSort(order)
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button {
                model.chooseFolder()
            } label: {
                Label("Choose Folder…", systemImage: "folder")
            }
            .disabled(model.isScanning)
            .accessibilityIdentifier("cueflux.toolbar.chooseFolder")
        }
        ToolbarItem(placement: .primaryAction) {
            Button {
                if model.isScanning {
                    model.stopScan()
                } else {
                    model.scan()
                }
            } label: {
                Label(model.isScanning ? "Stop" : "Scan", systemImage: model.isScanning ? "stop.fill" : "magnifyingglass")
            }
            .disabled(!model.isScanning && (model.folder == nil || !model.folderAvailable))
            .frame(minWidth: 72)
            .accessibilityIdentifier("cueflux.toolbar.scan")
            .accessibilityLabel(model.isScanning ? "Stop" : "Scan")
        }
        ToolbarItem(placement: .primaryAction) {
            Picker("Filter", selection: filterBinding) {
                Text("All Files").tag(ScanListFilter.allFiles)
                Text("Needs Optimization \(model.flaggedCount)").tag(ScanListFilter.needsOptimization)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .disabled(!model.filterEnabled)
            .accessibilityIdentifier("cueflux.toolbar.filter")
            .accessibilityLabel("Filter")
            .accessibilityValue(filterValue)
            .frame(minWidth: 280)
        }
    }

    private var filterValue: String {
        if model.filter == .needsOptimization {
            let count = model.flaggedCount
            let noun = count == 1 ? "file" : "files"
            return "Needs Optimization, \(count) \(noun)"
        }
        return "All Files"
    }

    private var filterBinding: Binding<ScanListFilter> {
        Binding(
            get: { model.filter },
            set: { next in
                Task { @MainActor in model.setFilter(next) }
            }
        )
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("Choose a Folder to Scan", systemImage: "film.stack")
        } description: {
            Text("CueFlux finds Matroska files whose Cues are not at the front, so they are harder to stream.")
        } actions: {
            Button("Choose Folder…") {
                model.chooseFolder()
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("cueflux.emptyState.chooseFolder")
        }
        .accessibilityIdentifier("cueflux.emptyState")
    }

    private var readyState: some View {
        ContentUnavailableView {
            Label(model.readyTitle, systemImage: "film.stack")
        } description: {
            Text(model.readyDetail)
        } actions: {
            if model.folderAvailable {
                Button("Scan") {
                    model.scan()
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("cueflux.readyState.scan")
            } else {
                Button("Choose Folder…") {
                    model.chooseFolder()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .accessibilityIdentifier("cueflux.readyState")
    }

    private var resultsTable: some View {
        Table(model.visibleRows, selection: $selection, sortOrder: $model.sortOrder) {
            TableColumn("Name", value: \.nameKey) { row in
                Text(row.file.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(row.file.url.path)
                    .accessibilityIdentifier("cueflux.table.name")
                    .contextMenu { rowMenu(row) }
                    .onTapGesture(count: 2) { model.showInFinder(row) }
            }
            .width(min: 200, ideal: 360)

            TableColumn("Folder", value: \.folderKey) { row in
                Text(row.file.relativeFolder)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .accessibilityIdentifier("cueflux.table.folder")
            }
            .width(min: 140, ideal: 220, max: 360)

            TableColumn("Size", value: \.sizeKey) { row in
                Text(FileSizeText.string(row.file.size))
                    .monospacedDigit()
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .accessibilityIdentifier("cueflux.table.size")
            }
            .width(min: 80, ideal: 90, max: 120)

            TableColumn("Cues", value: \.cuesKey) { row in
                CuesCell(status: row.file.status)
            }
            .width(min: 120, ideal: 230, max: 320)
        }
        .tableStyle(.inset(alternatesRowBackgrounds: true))
        .accessibilityIdentifier("cueflux.table")
    }

    @ViewBuilder
    private func rowMenu(_ row: ScanRow) -> some View {
        Button("Show in Finder") {
            model.showInFinder(row)
        }
        Button("Copy Path") {
            let board = NSPasteboard.general
            board.clearContents()
            board.setString(row.file.url.path, forType: .string)
        }
    }
}

private struct CuesCell: View {
    var status: CuesStatus

    var body: some View {
        Label {
            Text(status.word)
                .foregroundStyle(wordColor)
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(glyphColor)
                .accessibilityHidden(true)
        }
        .help(help)
        .accessibilityLabel(voiceOver)
        .accessibilityIdentifier("cueflux.table.cues")
    }

    private var flagged: Bool { status.isFlagged }

    private var symbol: String {
        switch status {
        case .front: return "checkmark.circle"
        case .end: return "arrow.down.to.line"
        case .missing: return "minus.circle"
        case .corrupt: return "exclamationmark.triangle"
        case .unreadable: return "xmark.circle"
        }
    }

    private var glyphColor: Color {
        flagged ? WarningOrange.color : Color.green
    }

    private var wordColor: Color {
        flagged ? WarningOrange.color : Color.secondary
    }

    private var help: String {
        switch status {
        case .front:
            return "Cues come before the first Cluster. Ready for streaming."
        case .end:
            return "Cues come after the first Cluster. Optimizing moves them to the front."
        case .missing:
            return "This file has no Cues. Optimizing adds them at the front."
        case let .corrupt(reason):
            return "The Cues can't be used: \(reason.tooltipFragment). Optimizing rebuilds them."
        case let .unreadable(reason):
            return "CueFlux couldn't read this file: \(reason.text)."
        }
    }

    private var voiceOver: String {
        switch status {
        case .front: return "Cues at front"
        case .end: return "Cues at end. Needs optimization."
        case .missing: return "No Cues. Needs optimization."
        case .corrupt: return "Cues damaged. Needs optimization."
        case .unreadable: return "Couldn't read file. Needs attention."
        }
    }
}

private struct ScanBanner: View {
    var text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(WarningOrange.color)
                .accessibilityHidden(true)
            Text(text)
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(WarningOrange.color.opacity(0.12))
        .accessibilityIdentifier("cueflux.banner.warning")
        .accessibilityElement(children: .combine)
    }
}

private struct FooterBar: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 10) {
                if model.progressIndeterminate {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityIdentifier("cueflux.footer.progress")
                } else if let fraction = model.progressFraction {
                    ProgressView(value: fraction)
                        .progressViewStyle(.linear)
                        .frame(width: 140)
                        .accessibilityIdentifier("cueflux.footer.progress")
                        .accessibilityValue("\(Int((fraction * 100).rounded())) percent")
                }
                Text(model.footerSummary)
                    .font(.subheadline)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .accessibilityIdentifier("cueflux.footer.summary")
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(height: 30)
        }
        .background(.bar)
    }
}

enum FileSizeText {
    static func string(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
}
