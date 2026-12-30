import AppKit
import CueFluxCore
import Foundation
import MediaUI
import SwiftUI

/// Toolbar, banners, the file table or an empty state, and a 30 pt footer.
public struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @State private var selection: Set<ScanRow.ID> = []
    private let isEmbedded: Bool

    /// `isEmbedded` is false in the standalone app, which keeps its title and toolbar.
    /// The MediaForge host passes true and draws the 52 pt tool header itself.
    public init(isEmbedded: Bool = false) {
        self.isEmbedded = isEmbedded
    }

    public var body: some View {
        ScanScreen(model: model, selection: $selection, isEmbedded: isEmbedded)
    }
}

/// Chrome around the column. Each layer is a short modifier chain so the type checker finishes.
private struct ScanScreen: View {
    @ObservedObject var model: AppModel
    @Binding var selection: Set<ScanRow.ID>
    var isEmbedded: Bool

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
            .onChange(of: model.banner) { _, text in
                if let text { model.announce(text) }
            }
            .onChange(of: model.outcome?.title) { _, title in
                if let title { model.announce(title) }
            }
            .onChange(of: model.showsNoTrashNote) { _, show in
                if show { model.announce(model.noTrashVoiceOver) }
            }
    }

    private var identified: some View {
        titled
            .uiTestWindowID(UITestingLaunch.mainWindowID)
    }

    @ViewBuilder
    private var titled: some View {
        if isEmbedded {
            tooled
        } else {
            tooled
                .navigationTitle(model.windowTitle)
        }
    }

    @ViewBuilder
    private var tooled: some View {
        if isEmbedded {
            inset
        } else {
            inset
                .toolbar { ScanToolbar(model: model) }
        }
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
            pathStrip
            bannerSlot
            ScanCenter(model: model, selection: $selection)
        }
        .sheet(isPresented: optimizeSheetPresented) {
            OptimizeSheet(model: model)
        }
    }

    /// Full folder path under the toolbar. Hidden with no folder (Empty state).
    @ViewBuilder
    private var pathStrip: some View {
        if !model.folderPathDisplay.isEmpty {
            PathStrip(path: model.folderPathDisplay)
        }
    }

    private var optimizeSheetPresented: Binding<Bool> {
        Binding(
            get: { model.showsOptimizeSheet },
            set: { shown in
                if !shown { model.dismissOptimizeSheet() }
            }
        )
    }

    /// One banner. Scan warning, then optimize error, then Done, then the no-Trash note.
    @ViewBuilder
    private var bannerSlot: some View {
        if let text = model.banner {
            ScanBanner(text: text)
        } else if let outcome = model.outcome {
            OutcomeBanner(model: model, outcome: outcome)
        } else if model.showsNoTrashNote {
            NoTrashBanner(model: model)
        }
    }
}

private struct ScanToolbar: ToolbarContent {
    var model: AppModel

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            ChooseFolderButton(model: model)
            ScanStopButton(model: model)
            ToolbarGap()
            OptimizableToggle(model: model)
            ToolbarGap()
            OptimizeStopButton(model: model)
        }
    }
}

/// Trailing tool buttons for the standalone toolbar and the host's 52 pt header.
/// The 10 pt gaps match the standalone toolbar.
public struct CueFluxToolbarActions: View {
    @ObservedObject var model: AppModel

    public init(model: AppModel) {
        self.model = model
    }

    public var body: some View {
        HStack(spacing: 0) {
            ChooseFolderButton(model: model)
            ScanStopButton(model: model)
            ToolbarGap()
            OptimizableToggle(model: model)
            ToolbarGap()
            OptimizeStopButton(model: model)
        }
    }
}

/// 10 pt gap. `ToolbarSpacer` is newer than macOS 15, so the group uses a fixed spacer.
private struct ToolbarGap: View {
    var body: some View {
        Spacer().frame(width: 10).fixedSize()
    }
}

/// Path under the toolbar: folder glyph, middle-truncated path, hairline along the bottom.
private struct PathStrip: View {
    var path: String

    var body: some View {
        labeled
    }

    private var labeled: some View {
        stack
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Folder path")
            .accessibilityValue(path)
            .accessibilityIdentifier("cueflux.pathStrip")
    }

    private var stack: some View {
        VStack(spacing: 0) {
            row
            Divider()
        }
        .background { Color(nsColor: .windowBackgroundColor) }
    }

    private var row: some View {
        HStack(spacing: 6) {
            Image(systemName: "folder")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            pathText
        }
        .padding(.horizontal, 14)
        .frame(height: 28)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var pathText: some View {
        Text(path)
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.middle)
            .textSelection(.enabled)
            .help(path)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("cueflux.pathStrip.path")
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
        .disabled(model.isBusy)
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
        model.isScanning ? "Stop scanning" : "Scan"
    }

    private var isDisabled: Bool {
        if model.isScanning { return false }
        if model.isOptimizing { return true }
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

private struct OptimizableToggle: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Toggle("Filter Optimizable", isOn: isOn)
            .toggleStyle(.button)
            .disabled(!model.optimizableToggleEnabled)
            .help(model.optimizableToggleHelp)
            .accessibilityIdentifier("cueflux.toolbar.optimizable")
            .accessibilityLabel("Filter Optimizable")
            .accessibilityValue(voiceOverValue)
            .accessibilityHint(hint)
    }

    private var isOn: Binding<Bool> {
        Binding(
            get: { model.optimizableOnly },
            set: { model.setOptimizableOnly($0) }
        )
    }

    private var voiceOverValue: String {
        OptimizableToggleCopy.voiceOverValue(
            on: model.optimizableOnly,
            enabled: model.optimizableToggleEnabled
        )
    }

    private var hint: String {
        if model.optimizableToggleEnabled { return OptimizableToggleCopy.hint }
        return OptimizableToggleCopy.disabledHint
    }
}

private struct OptimizeStopButton: View {
    @ObservedObject var model: AppModel

    var body: some View {
        identified
    }

    private var identified: some View {
        control
            .accessibilityIdentifier("cueflux.toolbar.optimize")
            .accessibilityLabel(accessibilityName)
            .modifier(IdleCheckedValue(show: isIdle, count: model.checkedCount))
    }

    private var control: some View {
        Button(action: toggle) {
            label
        }
        .disabled(isDisabled)
        .help(help)
        .frame(minWidth: 112)
    }

    private var isIdle: Bool {
        !model.isOptimizing && !model.isStopping
    }

    private var accessibilityName: String {
        if model.isStopping { return "Stopping" }
        if model.isOptimizing { return "Stop optimizing" }
        return "Optimize Now"
    }

    private var help: String {
        if !model.isOptimizing && model.checkedCount == 0 {
            return "Check at least one file to optimize."
        }
        return ""
    }

    private var isDisabled: Bool {
        if model.isOptimizing { return model.isStopping }
        return !model.canOptimize
    }

    private func toggle() {
        if model.isOptimizing {
            model.stopOptimizing()
        } else {
            model.presentOptimizeSheet()
        }
    }

    @ViewBuilder
    private var label: some View {
        if model.isStopping {
            Label("Stopping…", systemImage: "stop.fill")
        } else if model.isOptimizing {
            Label("Stop", systemImage: "stop.fill")
        } else {
            Text("Optimize Now")
        }
    }
}

/// Checked count is the accessibility value only while Optimize Now is idle.
private struct IdleCheckedValue: ViewModifier {
    var show: Bool
    var count: Int

    @ViewBuilder
    func body(content: Content) -> some View {
        if show {
            content.accessibilityValue("\(count) checked")
        } else {
            content
        }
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
        } else if model.showsNothingToOptimize {
            NothingOptimizableState(model: model)
        } else if model.showsTable {
            ResultsTable(model: model, selection: $selection)
        } else {
            ReadyScanState(model: model)
        }
    }
}

/// Optimizable is on and every readable file already has Cues at the front.
private struct NothingOptimizableState: View {
    @ObservedObject var model: AppModel

    var body: some View {
        unavailable
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityIdentifier("cueflux.nothingOptimizable")
    }

    private var unavailable: some View {
        ContentUnavailableView {
            Label(NothingToOptimize.title, systemImage: "checkmark.circle")
        } description: {
            descriptionText
        } actions: {
            showAll
        }
    }

    private var descriptionText: Text {
        guard let line = model.nothingToOptimizeHiddenLine else {
            return Text(NothingToOptimize.body)
        }
        return Text(NothingToOptimize.body + "\n" + line)
    }

    private var showAll: some View {
        Button(NothingToOptimize.showAllTitle) {
            model.setOptimizableOnly(false)
        }
        .accessibilityIdentifier("cueflux.nothingOptimizable.showAll")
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
            checkboxColumn
            nameColumn
            folderColumn
            sizeColumn
            cuesColumn
        }
        .onKeyPress(.space) {
            guard !model.isBusy, !selection.isEmpty else { return .ignored }
            let ids = selection
            Task { @MainActor in model.toggleChecks(ids: ids) }
            return .handled
        }
        .contextMenu(forSelectionType: ScanRow.ID.self) { ids in
            RowContextMenu(model: model, ids: ids)
        }
        // SwiftUI TableColumn headers are Text-only, so the checkbox is overlaid on the first column's header.
        .overlay(alignment: .topLeading) {
            HeaderCheckbox(model: model)
                .frame(width: 30, height: 28)
                .contentShape(Rectangle())
        }
    }

    private var checkboxColumn: some TableColumnContent<ScanRow, Never> {
        TableColumn("", content: checkboxContent)
            .width(30)
    }

    private func checkboxContent(_ row: ScanRow) -> CheckboxCell {
        CheckboxCell(
            row: row,
            checked: model.checks.isChecked(row.file),
            enabled: OptimizeInteraction.checkboxEnabled(
                file: row.file,
                scanning: model.isScanning,
                optimizing: model.isOptimizing
            )
        ) { checked in
            model.setChecked(path: row.file.url.path, checked)
        }
    }

    private var rows: [ScanRow] {
        model.visibleRows
    }

    private var nameColumn: some TableColumnContent<ScanRow, ScanRowComparator> {
        TableColumn("Name", sortUsing: ScanRowComparator(column: .name)) { (row: ScanRow) -> NameCell in
            NameCell(row: row, model: model)
        }
        .width(min: 200, ideal: 360)
    }

    private var folderColumn: some TableColumnContent<ScanRow, ScanRowComparator> {
        TableColumn("Folder", sortUsing: ScanRowComparator(column: .folder)) { (row: ScanRow) -> FolderCell in
            FolderCell(row: row)
        }
        .width(min: 140, ideal: 220, max: 360)
    }

    private var sizeColumn: some TableColumnContent<ScanRow, ScanRowComparator> {
        TableColumn("Size", sortUsing: ScanRowComparator(column: .size)) { (row: ScanRow) -> SizeCell in
            SizeCell(row: row)
        }
        .width(min: 80, ideal: 90, max: 120)
    }

    private var cuesColumn: some TableColumnContent<ScanRow, ScanRowComparator> {
        TableColumn("Cues", sortUsing: ScanRowComparator(column: .cues)) { (row: ScanRow) -> CuesCell in
            CuesCell(
                status: row.file.status,
                activity: model.activities[row.id],
                selected: selection.contains(row.id)
            )
        }
        .width(min: 140, ideal: 230, max: 320)
    }
}

private struct NameCell: View {
    var row: ScanRow
    var model: AppModel

    var body: some View {
        title
            .help(row.file.url.path)
            .accessibilityIdentifier("cueflux.table.name")
            .accessibilityAction(named: "Show in Finder") { model.showInFinder(row) }
            .onTapGesture(count: 2) { model.showInFinder(row) }
    }

    private var title: some View {
        Text(row.file.name)
            .lineLimit(1)
            .truncationMode(.middle)
    }

}

/// Tri-state header. `Toggle` cannot show mixed, so this is a plain button.
private struct HeaderCheckbox: View {
    @ObservedObject var model: AppModel

    var body: some View {
        hinted
    }

    private var hinted: some View {
        identified
            .modifier(HeaderCheckHint(disabled: isDisabled))
    }

    private var identified: some View {
        button
            .accessibilityIdentifier("cueflux.table.headerCheckbox")
            .accessibilityLabel(HeaderCheckCopy.label)
            .accessibilityValue(HeaderCheckCopy.value(announcedState))
    }

    private var button: some View {
        Button(action: click) {
            Image(systemName: symbol)
                .frame(maxWidth: .infinity, minHeight: 16)
                .accessibilityHidden(true)
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
    }

    /// Nil means no optimizable rows. Busy is separate: the model still reports a state.
    private var isDisabled: Bool {
        model.headerCheckState == nil || model.isBusy
    }

    private var announcedState: HeaderCheckState? {
        isDisabled ? nil : model.headerCheckState
    }

    private var symbol: String {
        switch model.headerCheckState {
        case .checked:
            return "checkmark.square.fill"
        case .mixed:
            return "minus.square.fill"
        case .unchecked, nil:
            return "square"
        }
    }

    private func click() {
        Task { @MainActor in model.headerCheckClick() }
    }
}

private struct HeaderCheckHint: ViewModifier {
    var disabled: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if disabled {
            content.accessibilityHint(HeaderCheckCopy.disabledHint)
        } else {
            content
        }
    }
}

private struct CheckboxCell: View {
    var row: ScanRow
    var checked: Bool
    var enabled: Bool
    var setChecked: (Bool) -> Void

    var body: some View {
        if enabled {
            toggle
                .accessibilityAction(named: checked ? "Exclude" : "Include") {
                    setChecked(!checked)
                }
        } else {
            toggle
        }
    }

    private var toggle: some View {
        let reason = CheckboxHelp.disabledReason(row.file.status)
        return Toggle(CheckboxHelp.includeLabel(row.file.name), isOn: binding)
            .toggleStyle(.checkbox)
            .labelsHidden()
            .disabled(!enabled)
            .help(reason ?? "")
            .accessibilityLabel(CheckboxHelp.includeLabel(row.file.name))
            .accessibilityValue(enabled ? (checked ? "checked" : "unchecked") : "not selectable")
            .accessibilityHint(reason ?? "")
            .accessibilityIdentifier("cueflux.table.checkbox")
    }

    private var binding: Binding<Bool> {
        Binding(
            get: { checked },
            set: { value in
                let apply = setChecked
                Task { @MainActor in apply(value) }
            }
        )
    }
}

private struct RowContextMenu: View {
    var model: AppModel
    var ids: Set<ScanRow.ID>

    var body: some View {
        if ids.count == 1, let id = ids.first, let row = model.rows.first(where: { $0.id == id }) {
            Button("Show in Finder") {
                model.showInFinder(row)
            }
            Button("Copy Path") {
                model.copyPath(row.file.url.path)
            }
            Divider()
        }
        Button("Select All Optimizable") {
            model.selectAllOptimizable()
        }
        .disabled(!model.canSelectAllOptimizable)
        Button("Deselect All") {
            model.deselectAll()
        }
        .disabled(!model.canDeselectAll)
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
    var activity: OptimizeActivity?
    var selected: Bool
    @Environment(\.controlActiveState) private var controlActive

    var body: some View {
        content
            .accessibilityIdentifier("cueflux.table.cues")
    }

    private var emphasized: Bool { selected && controlActive == .key }

    @ViewBuilder
    private var content: some View {
        switch activity {
        case .waiting:
            WaitingCues(emphasized: emphasized)
        case let .optimizing(progress):
            OptimizingCues(progress: progress, emphasized: emphasized)
        case .verifying:
            VerifyingCues(emphasized: emphasized)
        case .optimized:
            OptimizedCues(selected: selected, emphasized: emphasized)
        case let .failed(failure):
            FailedCues(
                status: status,
                failure: failure,
                selected: selected,
                emphasized: emphasized
            )
        case nil:
            StatusFace(status: status, selected: selected, emphasized: emphasized)
        }
    }
}

/// Front stays fully visible. The Optimized tag truncates first.
private struct OptimizedCues: View {
    var selected: Bool
    var emphasized: Bool

    var body: some View {
        stack
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Cues at front. Optimized.")
    }

    private var stack: some View {
        HStack(spacing: 6) {
            face
            tag
        }
    }

    private var face: some View {
        StatusFace(status: .front, selected: selected, emphasized: emphasized)
            .fixedSize()
            .layoutPriority(2)
            .accessibilityHidden(true)
    }

    private var tag: some View {
        styledTag
            .help("Cues moved to the front by CueFlux.")
            .accessibilityIdentifier("cueflux.table.cues.optimizedTag")
            .accessibilityLabel("Cues at front. Optimized.")
    }

    private var styledTag: some View {
        Text("Optimized")
            .font(.system(size: 11))
            .foregroundStyle(tagColor)
            .layoutPriority(0)
            .lineLimit(1)
            .truncationMode(.tail)
    }

    private var tagColor: Color {
        emphasized ? Color.white : Color.secondary
    }
}

/// Status word stays intact. The failure tag truncates and keeps its full text in Help.
private struct FailedCues: View {
    var status: CuesStatus
    var failure: OptimizeFailure
    var selected: Bool
    var emphasized: Bool

    var body: some View {
        HStack(spacing: 6) {
            face
            tag
        }
    }

    private var face: some View {
        StatusFace(status: status, selected: selected, emphasized: emphasized)
            .fixedSize()
            .layoutPriority(2)
    }

    private var tag: some View {
        FailedTag(failure: failure, emphasized: emphasized, selected: selected)
            .layoutPriority(0)
            .lineLimit(1)
            .truncationMode(.tail)
    }
}

private struct StatusFace: View {
    var status: CuesStatus
    var selected: Bool
    var emphasized: Bool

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
        if emphasized { return .white }
        return flagged ? WarningOrange.color : Color.green
    }

    private var wordColor: Color {
        if emphasized { return .white }
        if selected { return .primary }
        return flagged ? WarningOrange.color : Color.secondary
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

private struct WaitingCues: View {
    var emphasized: Bool

    var body: some View {
        Label("Waiting", systemImage: "clock")
            .foregroundStyle(emphasized ? Color.white : Color.secondary)
            .accessibilityLabel("Waiting")
    }
}

private struct OptimizingCues: View {
    var progress: OptimizeProgress?
    var emphasized: Bool

    var body: some View {
        labeled
    }

    private var labeled: some View {
        row
            .help(label)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(voiceOver)
    }

    private var row: some View {
        HStack(spacing: 6) {
            title
            meter
        }
    }

    private var title: some View {
        Text("Pass 9 of 9 · 100%")
            .monospacedDigit()
            .hidden()
            .overlay(alignment: .leading) {
                Text(label)
                    .foregroundStyle(emphasized ? Color.white : Color.primary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            .layoutPriority(2)
    }

    @ViewBuilder
    private var meter: some View {
        if let progress {
            ProgressView(value: progress.fraction)
                .progressViewStyle(.linear)
                .controlSize(.mini)
                .frame(width: 70)
                .layoutPriority(0)
        } else {
            ProgressView()
                .controlSize(.small)
                .layoutPriority(0)
        }
    }

    private var label: String {
        progress?.rowLabel ?? "Optimizing…"
    }

    private var voiceOver: String {
        guard let progress else { return "Optimizing" }
        return "Pass \(progress.pass) of \(progress.passCount), \(progress.overallPercent) percent"
    }
}

private struct VerifyingCues: View {
    var emphasized: Bool

    var body: some View {
        HStack(spacing: 6) {
            Text("Verifying…")
                .foregroundStyle(emphasized ? Color.white : Color.primary)
            ProgressView()
                .controlSize(.small)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Verifying")
    }
}

private struct FailedTag: View {
    var failure: OptimizeFailure
    var emphasized: Bool
    var selected: Bool

    var body: some View {
        Label(failure.tag, systemImage: "xmark.octagon.fill")
            .foregroundStyle(color)
            .help(failure.detail)
            .accessibilityLabel("\(failure.tag). \(failure.detail)")
    }

    private var color: Color {
        if emphasized { return .white }
        if selected { return .primary }
        return .red
    }
}

private struct ScanBanner: View {
    var text: String

    var body: some View {
        BannerFrame(fill: BannerTint.warningFill, stroke: WarningOrange.color, identifier: "cueflux.banner.warning") {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(WarningOrange.color)
                    .accessibilityHidden(true)
                Text(text)
                    .font(.body)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct OutcomeBanner: View {
    @ObservedObject var model: AppModel
    var outcome: OptimizeOutcomeBanner
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        BannerFrame(fill: fill, stroke: stroke, identifier: identifier) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: symbol)
                    .foregroundStyle(stroke)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(outcome.title)
                        .font(.body)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(outcome.detail)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                if outcome.kind == .success {
                    Button("Show in Finder") {
                        model.showOptimizedInFinder()
                    }
                    .accessibilityIdentifier("cueflux.banner.showInFinder")
                }
                Button("Dismiss") {
                    model.dismissOutcome()
                }
                .accessibilityIdentifier("cueflux.banner.dismiss")
                .accessibilityLabel("Dismiss")
            }
        }
    }

    private var identifier: String {
        outcome.kind == .success ? "cueflux.banner.success" : "cueflux.banner.error"
    }

    private var symbol: String {
        outcome.kind == .success ? "checkmark.circle.fill" : "xmark.octagon.fill"
    }

    private var stroke: Color {
        outcome.kind == .success ? .green : .red
    }

    private var fill: Color {
        outcome.kind == .success ? BannerTint.successFill(scheme) : BannerTint.errorFill(scheme)
    }
}

private struct NoTrashBanner: View {
    @ObservedObject var model: AppModel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        BannerFrame(fill: BannerTint.infoFill(scheme), stroke: .accentColor, identifier: "cueflux.banner.noTrash") {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "externaldrive")
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
                note
                Spacer(minLength: 8)
                Button("Dismiss") {
                    model.dismissNoTrashNote()
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("cueflux.banner.noTrash.dismiss")
                .accessibilityLabel("Dismiss")
                .accessibilityHint("Hides this note for this folder.")
            }
        }
    }

    private var note: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(NoTrashNote.title(drives: [model.noTrashDriveName]))
                .font(.body)
            Text(NoTrashNote.detail)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.noTrashVoiceOver)
    }
}

private struct BannerFrame<Content: View>: View {
    var fill: Color
    var stroke: Color
    var identifier: String
    @ViewBuilder var content: () -> Content
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        content()
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(fill)
            .overlay {
                Rectangle().strokeBorder(stroke.opacity(0.45), lineWidth: contrast == .increased ? 2 : 1)
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 4)
            .accessibilityIdentifier(identifier)
            .transaction { transaction in
                if reduceMotion { transaction.animation = nil }
            }
    }
}

private enum BannerTint {
    static var warningFill: Color { WarningOrange.color.opacity(0.12) }

    static func successFill(_ scheme: ColorScheme) -> Color {
        if scheme == .dark { return Color.green.opacity(0.13) }
        return Color(red: 234.0 / 255.0, green: 246.0 / 255.0, blue: 236.0 / 255.0)
    }

    static func errorFill(_ scheme: ColorScheme) -> Color {
        if scheme == .dark { return Color.red.opacity(0.15) }
        return Color(red: 253.0 / 255.0, green: 236.0 / 255.0, blue: 238.0 / 255.0)
    }

    static func infoFill(_ scheme: ColorScheme) -> Color {
        if scheme == .dark { return Color.accentColor.opacity(0.12) }
        return Color(red: 241.0 / 255.0, green: 245.0 / 255.0, blue: 253.0 / 255.0)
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
                    fraction: model.progressFraction,
                    label: model.progressLabel,
                    value: model.progressValueText
                )
                if FooterPercent.isVisible(
                    isOptimizing: model.isOptimizing,
                    showsProgress: model.showsProgress,
                    optimizeFraction: model.optimizeFraction
                ), let fraction = model.optimizeFraction {
                    footerPercent(fraction)
                        .padding(.leading, -4)
                }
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

/// Percent in a fixed slot as wide as "100%", right-aligned, hidden from accessibility.
private func footerPercent(_ fraction: Double) -> some View {
    Text("100%")
        .hidden()
        .overlay(alignment: .trailing) {
            Text(FooterPercent.text(fraction))
        }
        .font(.system(size: 12).monospacedDigit())
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .accessibilityHidden(true)
        .accessibilityIdentifier("cueflux.footer.percent")
}

/// Indeterminate while counting, then a linear bar while files are checked.
private struct ScanningProgress: View {
    var indeterminate: Bool
    var fraction: Double?
    var label: String
    var value: String

    var body: some View {
        progress
    }

    @ViewBuilder
    private var progress: some View {
        if indeterminate {
            ProgressView()
                .controlSize(.small)
                .accessibilityIdentifier("cueflux.footer.progress")
                .accessibilityLabel(label)
                .accessibilityValue(value)
        } else if let fraction {
            ProgressView(value: fraction)
                .progressViewStyle(.linear)
                .frame(width: 140)
                .accessibilityIdentifier("cueflux.footer.progress")
                .accessibilityLabel(label)
                .accessibilityValue(value)
        }
    }
}

enum FileSizeText {
    static func string(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
}
