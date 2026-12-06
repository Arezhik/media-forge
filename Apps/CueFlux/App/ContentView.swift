import CueFluxCore
import Foundation
import MediaUI
import SwiftUI

/// Toolbar, optional warning banner, the file table or an empty state, and a 30 pt footer.
/// Phase 1 has no checkbox column, no Optimize item, and no drops.
struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @State private var selection: Set<ScanRow.ID> = []

    var body: some View {
        ScanScreen(model: model, selection: $selection)
    }
}

/// Chrome around the column. Each layer is a short modifier chain so the type checker finishes.
private struct ScanScreen: View {
    @ObservedObject var model: AppModel
    @Binding var selection: Set<ScanRow.ID>

    var body: some View {
        observing
    }

    private var observing: some View {
        identified
            .onChange(of: selection) { _, ids in
                Task { @MainActor in model.setSelection(ids) }
            }
            .onChange(of: model.sortOrder) { _, order in
                model.persistSort(order)
            }
    }

    private var identified: some View {
        titled
            .uiTestWindowID(UITestingLaunch.mainWindowID)
    }

    private var titled: some View {
        tooled
            .navigationTitle(model.windowTitle)
            .navigationSubtitle(model.windowSubtitle)
    }

    private var tooled: some View {
        inset
            .toolbar { ScanToolbar(model: model) }
    }

    private var inset: some View {
        column
            .safeAreaInset(edge: .bottom, spacing: 0) {
                FooterBar(model: model)
            }
            .frame(minWidth: 680, maxWidth: .infinity, minHeight: 420, maxHeight: .infinity)
    }

    private var column: some View {
        VStack(spacing: 0) {
            warningBanner
            ScanCenter(model: model, selection: $selection)
        }
    }

    @ViewBuilder
    private var warningBanner: some View {
        if let text = model.banner {
            ScanBanner(text: text)
        }
    }
}

private struct ScanToolbar: ToolbarContent {
    var model: AppModel

    var body: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            ChooseFolderButton(model: model)
        }
        ToolbarItem(placement: .primaryAction) {
            ScanStopButton(model: model)
        }
        ToolbarItem(placement: .primaryAction) {
            FilterPicker(model: model)
        }
    }
}

private struct ChooseFolderButton: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Button {
            model.chooseFolder()
        } label: {
            Label("Choose Folder…", systemImage: "folder")
        }
        .disabled(model.isScanning)
        .accessibilityIdentifier("cueflux.toolbar.chooseFolder")
    }
}

private struct ScanStopButton: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Button(action: toggle) {
            label
        }
        .disabled(isDisabled)
        .frame(minWidth: 72)
        .accessibilityIdentifier("cueflux.toolbar.scan")
        .accessibilityLabel(accessibilityName)
    }

    private var accessibilityName: String {
        model.isScanning ? "Stop" : "Scan"
    }

    private var isDisabled: Bool {
        if model.isScanning { return false }
        if model.folder == nil { return true }
        return !model.folderAvailable
    }

    private func toggle() {
        if model.isScanning {
            model.stopScan()
        } else {
            model.scan()
        }
    }

    @ViewBuilder
    private var label: some View {
        if model.isScanning {
            Label("Stop", systemImage: "stop.fill")
        } else {
            Label("Scan", systemImage: "magnifyingglass")
        }
    }
}

private struct FilterPicker: View {
    @ObservedObject var model: AppModel

    var body: some View {
        styled
            .accessibilityIdentifier("cueflux.toolbar.filter")
            .accessibilityLabel("Filter")
            .accessibilityValue(filterValue)
            .frame(minWidth: 280)
    }

    private var styled: some View {
        Picker("Filter", selection: filterBinding) {
            Text("All Files").tag(ScanListFilter.allFiles)
            Text("Needs Optimization \(model.flaggedCount)").tag(ScanListFilter.needsOptimization)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .disabled(!model.filterEnabled)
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
}

/// Empty folder, the scanning table, or the ready-to-scan state. One branch, no chrome.
private struct ScanCenter: View {
    @ObservedObject var model: AppModel
    @Binding var selection: Set<ScanRow.ID>

    var body: some View {
        states
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var states: some View {
        if model.folder == nil {
            EmptyFolderState(model: model)
        } else if model.showsTable {
            ResultsTable(model: model, selection: $selection)
        } else {
            ReadyScanState(model: model)
        }
    }
}

private struct EmptyFolderState: View {
    @ObservedObject var model: AppModel

    var body: some View {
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
}

/// Folder chosen and not yet listing files: ready to scan, or the share is unavailable.
private struct ReadyScanState: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ContentUnavailableView {
            Label(model.readyTitle, systemImage: "film.stack")
        } description: {
            Text(model.readyDetail)
        } actions: {
            action
        }
        .accessibilityIdentifier("cueflux.readyState")
    }

    @ViewBuilder
    private var action: some View {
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
}

private struct ResultsTable: View {
    @ObservedObject var model: AppModel
    @Binding var selection: Set<ScanRow.ID>

    var body: some View {
        table
            .tableStyle(.inset(alternatesRowBackgrounds: true))
            .accessibilityIdentifier("cueflux.table")
    }

    private var table: some View {
        Table(rows, selection: $selection, sortOrder: $model.sortOrder) {
            nameColumn
            folderColumn
            sizeColumn
            cuesColumn
        }
    }

    private var rows: [ScanRow] {
        model.visibleRows
    }

    private var nameColumn: some TableColumnContent<ScanRow, KeyPathComparator<ScanRow>> {
        TableColumn("Name", value: \ScanRow.nameKey) { (row: ScanRow) -> NameCell in
            NameCell(row: row, model: model)
        }
        .width(min: 200, ideal: 360)
    }

    private var folderColumn: some TableColumnContent<ScanRow, KeyPathComparator<ScanRow>> {
        TableColumn("Folder", value: \ScanRow.folderKey) { (row: ScanRow) -> FolderCell in
            FolderCell(row: row)
        }
        .width(min: 140, ideal: 220, max: 360)
    }

    private var sizeColumn: some TableColumnContent<ScanRow, KeyPathComparator<ScanRow>> {
        TableColumn("Size", value: \ScanRow.sizeKey) { (row: ScanRow) -> SizeCell in
            SizeCell(row: row)
        }
        .width(min: 80, ideal: 90, max: 120)
    }

    private var cuesColumn: some TableColumnContent<ScanRow, KeyPathComparator<ScanRow>> {
        TableColumn("Cues", value: \ScanRow.cuesKey) { (row: ScanRow) -> CuesCell in
            CuesCell(status: row.file.status)
        }
        .width(min: 120, ideal: 230, max: 320)
    }
}

private struct NameCell: View {
    var row: ScanRow
    var model: AppModel

    var body: some View {
        title
            .help(row.file.url.path)
            .accessibilityIdentifier("cueflux.table.name")
            .contextMenu { rowMenu }
            .onTapGesture(count: 2) { model.showInFinder(row) }
    }

    private var title: some View {
        Text(row.file.name)
            .lineLimit(1)
            .truncationMode(.middle)
    }

    @ViewBuilder
    private var rowMenu: some View {
        Button("Show in Finder") {
            model.showInFinder(row)
        }
        Button("Copy Path") {
            model.copyPath(row.file.url.path)
        }
    }
}

private struct FolderCell: View {
    var row: ScanRow

    var body: some View {
        Text(row.file.relativeFolder)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.middle)
            .accessibilityIdentifier("cueflux.table.folder")
    }
}

private struct SizeCell: View {
    var row: ScanRow

    var body: some View {
        Text(FileSizeText.string(row.file.size))
            .monospacedDigit()
            .frame(maxWidth: .infinity, alignment: .trailing)
            .accessibilityIdentifier("cueflux.table.size")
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
                ScanningProgress(
                    indeterminate: model.progressIndeterminate,
                    fraction: model.progressFraction
                )
                summary
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(height: 30)
        }
        .background(.bar)
    }

    private var summary: some View {
        Text(model.footerSummary)
            .font(.subheadline)
            .lineLimit(1)
            .truncationMode(.middle)
            .accessibilityIdentifier("cueflux.footer.summary")
    }
}

/// Indeterminate while counting, then a linear bar while files are checked.
private struct ScanningProgress: View {
    var indeterminate: Bool
    var fraction: Double?

    var body: some View {
        progress
    }

    @ViewBuilder
    private var progress: some View {
        if indeterminate {
            ProgressView()
                .controlSize(.small)
                .accessibilityIdentifier("cueflux.footer.progress")
        } else if let fraction {
            ProgressView(value: fraction)
                .progressViewStyle(.linear)
                .frame(width: 140)
                .accessibilityIdentifier("cueflux.footer.progress")
                .accessibilityValue(percentText(fraction))
        }
    }

    private func percentText(_ fraction: Double) -> String {
        let percent = Int((fraction * 100).rounded())
        return "\(percent) percent"
    }
}

enum FileSizeText {
    static func string(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
}
