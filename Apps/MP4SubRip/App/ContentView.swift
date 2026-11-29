import AppKit
import SwiftUI
import UniformTypeIdentifiers
import MP4SubRipCore
import MediaUI

/// The single queue window: a drop screen when empty, the queue otherwise.
/// The deployment target is macOS 15, so the queue is a SwiftUI `Table`.
/// Column show/hide is left out; it is optional for 0.7.0.
struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @State private var targeted = false
    @State private var selection = Set<QueueItem.ID>()
    @State private var sortOrder = [KeyPathComparator<QueueItem>]()
    @State private var optionHeld = false
    @State private var modeSelection = ExtractionMode.oneAtATime

    var body: some View {
        VStack(spacing: 0) {
            if !model.banners.isEmpty {
                bannerList
            }
            // No rows left, including after Clear Processed or the last remove, is the drop screen.
            if model.items.isEmpty {
                emptyDrop
            } else {
                queueTable
                saveToBar
            }
        }
        .frame(minWidth: 640, minHeight: 400)
        .onDrop(of: [.fileURL], isTargeted: $targeted, perform: handleDrop)
        .overlay {
            if targeted {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(Color.accentColor, lineWidth: 3)
                    .padding(6)
                    .allowsHitTesting(false)
            }
        }
        .toolbar { toolbar }
        .navigationSubtitle(model.runPresentation.toolbarSubtitle)
        // Commands read this focused value. Settings does not publish one.
        .focusedSceneValue(\.queueCommands, model.commands)
        .background {
            QueueWindowMarker().allowsHitTesting(false)
            WindowEvents(name: "Queue").allowsHitTesting(false)
            QueueKeyReader(optionHeld: $optionHeld, onTextField: { focused in
                model.commands.setTextFieldFocused(focused)
            }, onCommand: { command in
                let context = MenuContext(
                    hasFocusedQueue: true,
                    textFieldFocused: false,
                    hasRows: !model.items.isEmpty,
                    flags: model.commands.flags
                )
                guard MenuCommandCatalog.isEnabled(command, in: context) else { return false }
                model.applyMenuCommand(command)
                return true
            })
            .allowsHitTesting(false)
        }
        .onChange(of: selection) {
            let ids = selection
            DispatchQueue.main.async {
                model.setSelection(ids)
            }
        }
        .onChange(of: model.selectionIDs) {
            if selection != model.selectionIDs {
                selection = model.selectionIDs
            }
        }
        .onAppear { modeSelection = model.extractionMode }
        .onChange(of: model.extractionMode) {
            if modeSelection != model.extractionMode {
                modeSelection = model.extractionMode
            }
        }
        .onChange(of: modeSelection) {
            let value = modeSelection
            DispatchQueue.main.async {
                model.setExtractionMode(value)
                if model.extractionMode != value {
                    modeSelection = model.extractionMode
                }
            }
        }
    }

    private var tableRows: [QueueItem] {
        sortOrder.isEmpty ? model.items : model.items.sorted(using: sortOrder)
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        // Every toolbar button is also in the menu bar (AppCommands).
        ToolbarItemGroup(placement: .automatic) {
            Button("Add Files") { model.showOpenPanel() }
                .help("Add Files (⌘O)")
            Button(optionHeld ? "Clear All Finished" : "Clear Processed") {
                model.clearProcessed(includingFailed: optionHeld)
            }
            .disabled(optionHeld ? !model.commands.flags.canClearAllFinished : !model.commands.flags.canClearProcessed)
            .help(optionHeld
                  ? "Clear All Finished removes failed rows too (⌥⌘⌫). Files on disk stay."
                  : "Clear Processed (⇧⌘K). Failed rows stay so they can be retried.")
            Button("Cancel All") { model.cancelAll() }
                .disabled(!model.commands.flags.isRunning)
            // macOS 14+: SettingsLink. The old showSettingsWindow: action does nothing (PGS2SRT #7).
            SettingsLink {
                Text("Settings…")
            }
        }
        ToolbarItemGroup(placement: .primaryAction) {
            if model.commands.flags.isRunning {
                Button("Stop") { model.stopExtraction() }
                    .buttonStyle(.borderedProminent)
                    .help("Stop (⌘.)")
                    .accessibilityIdentifier("primaryAction")
            } else {
                Button("Extract Subtitles") { model.extractSubtitles() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.commands.flags.canExtract)
                    .help("Extract Subtitles (⌘↩ or ⌘R)")
                    .accessibilityIdentifier("primaryAction")
            }
        }
    }

    private var emptyDrop: some View {
        ContentUnavailableView {
            Label("Drop \(AppIdentity.inputDescription) files here", systemImage: "tray.and.arrow.down")
        } description: {
            Text("Or drop a folder, or choose Add Files (⌘O). Then click Extract Subtitles.")
        } actions: {
            Button("Add Files") { model.showOpenPanel() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("emptyDrop")
    }

    private var bannerList: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(model.banners.enumerated()), id: \.offset) { index, banner in
                HStack {
                    Image(systemName: "info.circle")
                    Text(banner)
                        .accessibilityIdentifier("intakeBanner")
                    Spacer()
                    Button("Dismiss") { model.dismissBanner(at: index) }
                        .buttonStyle(.link)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.quaternary)
    }

    private var queueTable: some View {
        Table(tableRows, selection: $selection, sortOrder: $sortOrder) {
            TableColumn("Name", value: \.fileName) { item in
                NameCell(item: item)
            }
            .width(min: 200, ideal: 264)

            TableColumn("Subtitle Tracks") { item in
                TracksCell(item: item)
            }
            .width(min: 120, ideal: 180, max: 280)

            TableColumn("Status") { item in
                StatusCell(item: item, runIsActive: model.commands.flags.isRunning)
            }
            .width(min: 140, ideal: 176, max: 240)

            TableColumn("Output") { item in
                OutputCell(item: item, alwaysIncludeLanguageCode: model.alwaysIncludeLanguageCode)
            }
            .width(min: 120, ideal: 196, max: 320)

            TableColumn("") { item in
                ActionsCell(item: item)
            }
            .width(min: 56, ideal: 56, max: 56)
        }
        .tableStyle(.inset(alternatesRowBackgrounds: true))
        .contextMenu(forSelectionType: QueueItem.ID.self) { ids in
            QueueSelectionMenu(model: model, ids: ids)
        } primaryAction: { ids in
            model.reveal(ids: ids)
        }
    }

    /// Widest first. Each step is used only when the one above does not fit:
    /// hide the summary, shrink Save to, hide the ETA line, then a menu-style Mode.
    private var saveToBar: some View {
        ViewThatFits(in: .horizontal) {
            saveToContents(showsSummary: true, saveToMaxWidth: 300, showsCaption: true, menuMode: false)
            saveToContents(showsSummary: false, saveToMaxWidth: 300, showsCaption: true, menuMode: false)
            saveToContents(showsSummary: false, saveToMaxWidth: 180, showsCaption: true, menuMode: false)
            saveToContents(showsSummary: false, saveToMaxWidth: 180, showsCaption: false, menuMode: false)
            saveToContents(showsSummary: false, saveToMaxWidth: 180, showsCaption: false, menuMode: true)
        }
        .frame(height: 56)
        .padding(.horizontal, 16)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }

    private var barSummary: String {
        model.runPresentation.leadingSummary ?? model.queueSummary
    }

    private var parallelFileCount: Int {
        model.parallelConcurrency
    }

    private func saveToContents(
        showsSummary: Bool,
        saveToMaxWidth: CGFloat,
        showsCaption: Bool,
        menuMode: Bool
    ) -> some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Text("Save to:")
                saveToMenu(maxWidth: saveToMaxWidth)
            }
            .disabled(model.commands.flags.isRunning)
            .help(model.commands.flags.isRunning ? "Output folder can't be changed while extracting." : "Where the .srt files are written")
            if showsSummary {
                Text(barSummary)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .monospacedDigit()
                    .help(model.runPresentation.leadingHelp)
            }
            Spacer(minLength: 12)
            trailingCluster(showsCaption: showsCaption, menuMode: menuMode)
        }
    }

    private func trailingCluster(showsCaption: Bool, menuMode: Bool) -> some View {
        HStack(spacing: 12) {
            if model.runPresentation.phase == .finished && model.runPresentation.showsFinder {
                Button {
                    model.revealRunOutputs()
                } label: {
                    Label("Show in Finder", systemImage: "arrow.up.forward.app")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("showRunOutputsButton")
            }
            if model.runPresentation.showsColumn {
                progressColumn(model.runPresentation, showsCaption: showsCaption)
            }
            extractionModePicker(menu: menuMode)
        }
    }

    private func progressColumn(_ presentation: RunPresentation, showsCaption: Bool) -> some View {
        VStack(alignment: .trailing, spacing: 3) {
            if showsCaption {
                Text(presentation.caption.isEmpty ? " " : presentation.caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .monospacedDigit()
                    .opacity(presentation.caption.isEmpty ? 0 : 1)
                    .accessibilityIdentifier("batchProgressCaption")
                    .accessibilityHidden(presentation.caption.isEmpty)
                    .fixedSize(horizontal: !presentation.caption.isEmpty, vertical: true)
            }
            ProgressView(value: presentation.fraction, total: 1.0)
                .frame(minWidth: 120, idealWidth: 152, maxWidth: 152)
                .transaction { $0.animation = nil }
                .accessibilityIdentifier("batchProgress")
                .accessibilityLabel("Progress")
                .accessibilityValue(presentation.accessibilityValue)
                .help(presentation.caption)
        }
        .frame(minWidth: 120, alignment: .trailing)
    }

    @ViewBuilder
    private func extractionModePicker(menu: Bool) -> some View {
        if menu {
            styledModePicker(.menu)
        } else {
            styledModePicker(.segmented)
        }
    }

    private func styledModePicker<Style: PickerStyle>(_ style: Style) -> some View {
        Picker("Mode", selection: $modeSelection) {
            Text(ExtractionMode.oneAtATime.title)
                .tag(ExtractionMode.oneAtATime)
                .accessibilityIdentifier("extractionModeOneAtATime")
                .help("Extract one file at a time")
            Text(ExtractionMode.parallel.title)
                .tag(ExtractionMode.parallel)
                .accessibilityIdentifier("extractionModeParallel")
                .help("Extract up to \(parallelFileCount) files at once")
        }
        .pickerStyle(style)
        .labelsHidden()
        .fixedSize()
        .disabled(model.commands.flags.isRunning)
        .accessibilityLabel("Mode")
        .accessibilityIdentifier("extractionModePicker")
        .accessibilityValue(modeAccessibilityValue)
        .help(modeHelp)
    }

    private var modeHelp: String {
        modeSelection == .parallel
            ? "Extract up to \(parallelFileCount) files at once"
            : "Extract one file at a time"
    }

    private var modeAccessibilityValue: String {
        switch modeSelection {
        case .oneAtATime:
            return "One at a Time"
        case .parallel:
            return "Parallel, up to \(parallelFileCount) files at once"
        }
    }

    private func saveToMenu(maxWidth: CGFloat) -> some View {
        Menu {
            Button {
                model.setOutputPlacement(SettingsKey.placementNextToSource)
            } label: {
                if model.outputChoice.placement != SettingsKey.placementFolder {
                    Label("Same Folder as Input Files", systemImage: "checkmark")
                } else {
                    Text("Same Folder as Input Files")
                }
            }
            if !model.outputChoice.recents.isEmpty {
                Divider()
                Section("Recent Folders") {
                    ForEach(model.outputChoice.recents) { recent in
                        Button {
                            model.selectRecentFolder(recent.path)
                        } label: {
                            RecentFolderLabel(
                                recent: recent,
                                selected: model.outputChoice.placement == SettingsKey.placementFolder
                                    && model.outputChoice.folderPath == recent.path
                            )
                        }
                    }
                }
            }
            Divider()
            Button {
                model.chooseOutputFolder()
            } label: {
                HStack {
                    Text("Choose Folder…")
                    Spacer(minLength: 16)
                    Text("⇧⌘O").foregroundStyle(.secondary)
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "folder")
                Text(model.saveToTitle)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .frame(minWidth: 180, maxWidth: maxWidth, alignment: .leading)
        }
        .menuStyle(.button)
        .accessibilityIdentifier("saveToMenu")
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard FileDrop.hasFileURL(providers) else { return false }
        Task {
            let urls = await FileDrop.loadFileURLs(from: providers)
            if !urls.isEmpty {
                await MainActor.run {
                    model.importURLs(urls)
                }
            }
        }
        return true
    }
}

private struct NameCell: View {
    @EnvironmentObject private var model: AppModel
    let item: QueueItem

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "play.rectangle.fill")
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.fileName)
                    .font(.system(size: 13))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .accessibilityIdentifier("queueFileName")
                let parent = DisplayPath.parent(item.path, home: NSHomeDirectory())
                if !parent.isEmpty {
                    Text(parent)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        }
        .help(item.path)
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if model.highlightedIDs.contains(item.id) {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.accentColor.opacity(0.28))
            }
        }
    }
}

private struct TracksCell: View {
    let item: QueueItem

    var body: some View {
        let chips = TrackChips.chips(tracks: item.tracks, languageName: Self.languageName)
        let help = TrackChips.columnHelp(tracks: item.tracks, languageName: Self.languageName)
        Group {
            if item.status == .probing {
                Color.clear.frame(height: 18)
            } else if chips.isEmpty {
                Text("None")
                    .foregroundStyle(.secondary)
            } else {
                chipRow(chips)
            }
        }
        .help(help)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func chipRow(_ chips: [TrackChipModel]) -> some View {
        ViewThatFits(in: .horizontal) {
            chipsHStack(Array(chips.prefix(chips.count)), extra: 0)
            chipsHStack(Array(chips.prefix(2)), extra: max(0, chips.count - 2))
            chipsHStack(Array(chips.prefix(1)), extra: max(0, chips.count - 1))
            PlusChip(count: chips.count)
        }
    }

    private func chipsHStack(_ chips: [TrackChipModel], extra: Int) -> some View {
        HStack(spacing: 4) {
            ForEach(chips) { chip in
                TrackChipView(chip: chip)
            }
            if extra > 0 {
                PlusChip(count: extra)
            }
        }
    }

    private static func languageName(_ code: String) -> String? {
        Locale.current.localizedString(forLanguageCode: code)
    }
}

private struct TrackChipView: View {
    let chip: TrackChipModel

    var body: some View {
        HStack(spacing: 3) {
            if let symbol = chip.symbol {
                Image(systemName: symbol)
                    .font(.system(size: 10))
            }
            Text(chip.title)
            if let mark = chip.mark {
                Text("· \(mark)")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.system(size: 11, weight: .medium))
        .lineLimit(1)
        .padding(.horizontal, 6)
        .frame(height: 18)
        .background {
            if chip.style == .bitmap {
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(Color.primary.opacity(0.35))
            } else {
                RoundedRectangle(cornerRadius: 5)
                    .fill(.quaternary)
            }
        }
    }
}

private struct PlusChip: View {
    let count: Int

    var body: some View {
        Text("+\(count)")
            .font(.system(size: 11, weight: .medium))
            .lineLimit(1)
            .padding(.horizontal, 6)
            .frame(height: 18)
            .background {
                RoundedRectangle(cornerRadius: 5)
                    .fill(.quaternary)
            }
    }
}

private struct StatusCell: View {
    let item: QueueItem
    let runIsActive: Bool

    var body: some View {
        let text = QueueRowText.summary(item.status, runIsActive: runIsActive)
        let help = QueueRowText.help(for: item, languageName: Self.languageName) ?? ""
        HStack(spacing: 6) {
            statusIcon
            statusLabel(text)
        }
        .help(help)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("queueStatus")
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch item.status {
        case .working:
            ProgressView()
                .controlSize(.small)
        case .done:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case .skippedExists:
            Image(systemName: "checkmark.circle")
                .foregroundStyle(.green)
        case .noSubtitles:
            Image(systemName: "minus.circle")
                .foregroundStyle(.secondary)
        case .imageSubsOnly:
            Image(systemName: "photo")
                .foregroundStyle(.secondary)
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
        case .probing, .waiting, .canceled, .skipped:
            Image(systemName: "clock")
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func statusLabel(_ text: String) -> some View {
        switch item.status {
        case .working:
            HStack(spacing: 6) {
                if let percent = item.status.progressPercent {
                    ProgressView(value: Double(percent), total: 100)
                        .frame(maxWidth: 72)
                    Text("\(percent)%")
                        .font(.callout)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                } else {
                    Text("Extracting")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        case .done:
            Text(text)
                .font(.callout)
                .foregroundStyle(.green)
                .lineLimit(1)
        case .skippedExists:
            Text(text)
                .font(.callout)
                .lineLimit(1)
        case .failed:
            Text(text)
                .font(.callout)
                .foregroundStyle(.red)
                .lineLimit(1)
        default:
            Text(text)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
    }

    private static func languageName(_ code: String) -> String? {
        Locale.current.localizedString(forLanguageCode: code)
    }
}

private struct OutputCell: View {
    let item: QueueItem
    var alwaysIncludeLanguageCode = false

    var body: some View {
        switch OutputColumnBuilder.make(for: item, alwaysIncludeLanguageCode: alwaysIncludeLanguageCode) {
        case .dash:
            Text("—")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .needsOCR:
            Text(OutputColumnBuilder.needsOCRText)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
        case let .files(first, extra, help):
            HStack(spacing: 4) {
                Text(first)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if extra > 0 {
                    PlusChip(count: extra)
                }
            }
            .help(help)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct ActionsCell: View {
    @EnvironmentObject private var model: AppModel
    let item: QueueItem

    var body: some View {
        HStack(spacing: 2) {
            if !item.status.outputPaths.isEmpty {
                IconAction(systemName: "magnifyingglass", help: "Reveal in Finder", label: "Reveal \(item.fileName) in Finder") {
                    model.reveal(ids: [item.id])
                }
            }
            if item.status.canRetry {
                IconAction(systemName: "arrow.clockwise", help: "Retry", label: "Retry \(item.fileName)") {
                    model.retry(ids: [item.id])
                }
            }
            if item.status.canRemove {
                IconAction(systemName: "xmark", help: "Remove from the list. The file on disk is not touched.", label: "Remove \(item.fileName) from the list") {
                    model.remove(ids: [item.id])
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

private struct IconAction: View {
    let systemName: String
    let help: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
        }
        .buttonStyle(.borderless)
        .help(help)
        .accessibilityLabel(label)
    }
}

private struct RecentFolderLabel: View {
    let recent: RecentFolderRecord
    let selected: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: selected ? "checkmark" : "folder")
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 1) {
                Text(DisplayPath.folderName(recent.path))
                Text(DisplayPath.abbreviated(recent.path, home: NSHomeDirectory()))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct QueueSelectionMenu: View {
    let model: AppModel
    let ids: Set<QueueItem.ID>

    var body: some View {
        let commands = MenuCommandCatalog.contextCommands(RowActionSet.forSelection(model.items, ids: ids))
        ForEach(commands, id: \.self) { command in
            Button(MenuCommandCatalog.contextTitle(command)) {
                model.applyMenuCommand(command, ids: ids)
            }
        }
    }
}

/// Option swaps Clear Processed to Clear All Finished.
/// Delete, Select All, and Space stay with a text field. ⌘R extracts.
/// The menu shows those shortcuts; this monitor runs first so a text field is not also a row action.
private struct QueueKeyReader: NSViewRepresentable {
    @Binding var optionHeld: Bool
    var onTextField: (Bool) -> Void
    var onCommand: (MenuCommand) -> Bool

    func makeNSView(context: Context) -> QueueKeyView {
        let view = QueueKeyView()
        bind(view)
        return view
    }

    func updateNSView(_ nsView: QueueKeyView, context: Context) {
        bind(nsView)
    }

    private func bind(_ view: QueueKeyView) {
        view.onOption = { held in
            if optionHeld != held { optionHeld = held }
        }
        view.onTextField = onTextField
        view.onCommand = onCommand
    }
}

private final class QueueKeyView: NSView {
    var onOption: (Bool) -> Void = { _ in }
    var onTextField: (Bool) -> Void = { _ in }
    var onCommand: (MenuCommand) -> Bool = { _ in false }
    private var flagsMonitor: Any?
    private var keyMonitor: Any?
    private var editingObservers: [NSObjectProtocol] = []
    private var lastEditing: Bool?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard flagsMonitor == nil, window != nil else { return }
        flagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            let held = event.modifierFlags.contains(.option)
            DispatchQueue.main.async { self?.onOption(held) }
            self?.publishEditing(self?.window?.firstResponder is NSTextView)
            return event
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            guard event.window?.identifier == QueueWindow.marker else { return event }
            let editing = event.window?.firstResponder is NSTextView
            self.publishEditing(editing)
            guard let command = Self.monitorCommand(for: event) else { return event }
            if editing == true && !MenuCommandCatalog.performsQueueAction(command, textFieldFocused: true) {
                Self.editText(command, event: event)
                return nil
            }
            let handled = self.onCommand(command)
            return handled ? nil : event
        }
        editingObservers.append(NotificationCenter.default.addObserver(
            forName: NSText.didBeginEditingNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let view = note.object as? NSView else { return }
            guard view.window?.identifier == QueueWindow.marker else { return }
            self?.publishEditing(true)
        })
        editingObservers.append(NotificationCenter.default.addObserver(
            forName: NSText.didEndEditingNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let view = note.object as? NSView else { return }
            guard view.window?.identifier == QueueWindow.marker else { return }
            DispatchQueue.main.async { [weak self] in
                self?.publishEditing(self?.window?.firstResponder is NSTextView)
            }
        })
        let held = NSEvent.modifierFlags.contains(.option)
        DispatchQueue.main.async { [weak self] in self?.onOption(held) }
        publishEditing(window?.firstResponder is NSTextView)
    }

    /// Chords the menu key equivalent would steal from a text field, plus ⌘R (no visible item).
    private static func monitorCommand(for event: NSEvent) -> MenuCommand? {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let command = flags.contains(.command)
        let shift = flags.contains(.shift)
        let option = flags.contains(.option)
        let control = flags.contains(.control)
        if control { return nil }
        // Delete (51) and Forward Delete (117). ⌥⌘⌫ is Clear All and stays on the menu.
        if event.keyCode == 51 || event.keyCode == 117 {
            guard !command && !shift && !option else { return nil }
            return .remove
        }
        if event.keyCode == 49 && flags.isEmpty {
            return .quickLook
        }
        if event.keyCode == 0 && command && !shift && !option {
            return .selectAll
        }
        if event.keyCode == 15 && command && !shift && !option {
            return .extract
        }
        return nil
    }

    private static func editText(_ command: MenuCommand, event: NSEvent) {
        switch command {
        case .remove:
            if event.keyCode == 117 {
                NSApp.sendAction(#selector(NSText.deleteForward(_:)), to: nil, from: nil)
            } else {
                NSApp.sendAction(#selector(NSText.deleteBackward(_:)), to: nil, from: nil)
            }
        case .selectAll:
            NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil)
        case .quickLook:
            guard let text = event.window?.firstResponder as? NSTextView else { return }
            text.insertText(" ", replacementRange: text.selectedRange())
        default:
            break
        }
    }

    private func publishEditing(_ editing: Bool?) {
        let editing = editing ?? false
        guard lastEditing != editing else { return }
        lastEditing = editing
        let report = onTextField
        DispatchQueue.main.async {
            report(editing)
        }
    }

    deinit {
        if let flagsMonitor { NSEvent.removeMonitor(flagsMonitor) }
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        for observer in editingObservers {
            NotificationCenter.default.removeObserver(observer)
        }
    }
}

/// Tags the queue window so a Dock or Open With drop can tell it from Settings.
private struct QueueWindowMarker: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        QueueWindowClaim()
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        (nsView as? QueueWindowClaim)?.claim()
    }
}

private final class QueueWindowClaim: NSView {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        claim()
    }

    func claim() {
        window?.identifier = QueueWindow.marker
    }
}

