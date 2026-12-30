import AppKit
import SwiftUI
import UniformTypeIdentifiers
import PGSCore
import MediaUI

public struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var targeted = false

    public init() {}

    public var body: some View {
        let inputs = QueueActionInputs(
            canReview: canReviewSelected,
            canCancel: model.hasCancellableWork,
            canClear: model.canClearFinished
        )
        if IssueDiagnosticLog.stableCommands {
            let _ = IssueDiagnosticLog.recordQueueFocus(candidate: true, inputs: inputs)
            queueChrome.background {
                QueueCommandFocus(
                    inputs: inputs,
                    review: { reviewSelected(newWindow: false) },
                    reviewNewWindow: { reviewSelected(newWindow: true) }
                )
                .equatable()
            }
        } else {
            let _ = IssueDiagnosticLog.recordQueueFocus(candidate: false, inputs: inputs)
            queueChrome.focusedSceneValue(\.queueActions, QueueActions(
                review: { reviewSelected(newWindow: false) },
                reviewNewWindow: { reviewSelected(newWindow: true) },
                canReview: inputs.canReview
            ))
        }
    }

    private var queueChrome: some View {
        VStack(spacing: 0) {
            header
            if model.skippedDropBanner != nil || !model.banners.isEmpty {
                bannerList
            }
            // No rows left, including after Clear Finished or the last remove, is the drop screen.
            if model.items.isEmpty {
                emptyDrop
            } else {
                queueList
            }
            footer
        }
        .frame(minWidth: 560, minHeight: 420)
        .background(Color(nsColor: .windowBackgroundColor))
        .onDrop(of: [.fileURL], isTargeted: $targeted, perform: handleDrop)
        .overlay {
            if targeted {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(Color.accentColor, lineWidth: 3)
                    .padding(6)
                    .allowsHitTesting(false)
            }
        }
        .navigationTitle("PGS2SRT")
        .toolbar {
            ToolbarItemGroup {
                Button("Open…") { model.showOpenPanel() }
                Button("Cancel All") { model.cancelAll() }
                    .disabled(!model.hasCancellableWork)
                Button("Clear Finished") { model.clearFinished() }
                    .disabled(!model.canClearFinished)
                SettingsToolbarButton()
            }
        }
        .uiTestWindowID(QueueWindow.marker.rawValue, onClaim: recordQueueWindowClaim)
        .onChange(of: model.reviewOpenRequest) { _, request in
            guard let request else { return }
            openWindow(id: "review", value: request)
            model.reviewOpenRequest = nil
        }
    }

    private var canReviewSelected: Bool {
        guard let id = model.selectedItemID else { return false }
        return model.reviewFile(for: id) != nil
    }

    private func reviewSelected(newWindow: Bool) {
        guard let id = model.selectedItemID else { return }
        model.requestReview(itemID: id, newWindow: newWindow)
    }

    /// Hint only. The app name stays in the title bar.
    private var header: some View {
        Text("Drop Blu-ray .sup files, .mkv files, or a folder. Each file becomes an .srt subtitle.")
            .font(.system(size: 13))
            .foregroundStyle(.secondary)
            .lineSpacing(5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 12)
            .accessibilityIdentifier("queueHint")
    }

    private var bannerList: some View {
        VStack(spacing: 8) {
            if let banner = model.skippedDropBanner {
                skippedDropBanner(banner)
            }
            ForEach(Array(model.banners.enumerated()), id: \.offset) { index, banner in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "info.circle")
                        .foregroundStyle(Color(nsColor: .systemBlue))
                    Text(banner)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("intakeBanner")
                    Button("Dismiss") { model.dismissBanner(at: index) }
                        .buttonStyle(.borderless)
                }
                .padding(10)
                .background {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color(nsColor: .systemBlue).opacity(0.10))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Color(nsColor: .systemBlue).opacity(0.45), lineWidth: 0.5)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .animation(reduceMotion ? nil : .default, value: model.skippedDropBanner)
        .onChange(of: model.skippedDropBanner) { _, banner in
            guard let banner else { return }
            postSkippedDropAnnouncement(banner)
        }
    }

    private func skippedDropBanner(_ banner: SkippedDropBanner) -> some View {
        let dark = colorScheme == .dark
        return HStack(alignment: .center, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 16))
                .foregroundStyle(WarningOrange.color)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(banner.title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail = banner.detail {
                    Text(detail)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(banner.accessibilityLabel)
            .accessibilityIdentifier("skippedDropBanner")
            Button("Dismiss") { model.dismissSkippedDropBanner() }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("skippedDropBannerDismiss")
                .accessibilityLabel("Dismiss skipped files warning")
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 10)
        .background {
            RoundedRectangle(cornerRadius: 8)
                .fill(dark ? Color.orange.opacity(0.16) : Color(red: 1, green: 242.0 / 255.0, blue: 224.0 / 255.0))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(WarningOrange.color.opacity(dark ? 0.42 : 0.32), lineWidth: 0.5)
        }
    }

    private func postSkippedDropAnnouncement(_ banner: SkippedDropBanner) {
        NSAccessibility.post(
            element: NSApp as Any,
            notification: .announcementRequested,
            userInfo: [
                .announcement: banner.accessibilityLabel,
                .priority: NSAccessibilityPriorityLevel.high.rawValue
            ]
        )
    }

    private var emptyDrop: some View {
        VStack(spacing: 12) {
            Image(systemName: "captions.bubble")
                .font(.system(size: 42))
                .foregroundStyle(targeted ? Color.accentColor : Color.secondary)
            Text(targeted ? "Drop to convert" : "Drop .sup or .mkv files, or a folder")
                .font(.system(size: 15, weight: .semibold))
            Text("You can also click Open…. An .mkv uses the PGS subtitle tracks inside it.")
                .font(.system(size: 12.5))
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 380)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [7, 5]))
                .foregroundStyle(targeted ? Color.accentColor : Color.secondary.opacity(0.45))
                .padding(16)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("emptyDrop")
    }

    private var queueList: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(model.items) { item in
                    queueRow(item)
                    Divider()
                        .padding(.horizontal, 16)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func queueRow(_ item: ConversionItem) -> some View {
        let _ = model.reviewRevision
        return VStack(spacing: 0) {
            QueueRow(
                item: item,
                selected: model.selectedItemID == item.id,
                summary: model.summary(for: item),
                showTrackPicker: model.preferences.chooseMKVTrack && (item.listedTracks?.count ?? 0) >= 2,
                trackSelection: item.selectedTrackIDs,
                onTrackSelection: { ids in
                    model.setSelectedTracks(id: item.id, trackIDs: ids)
                },
                onTrackPickerDismiss: {
                    model.confirmTrackSelection(id: item.id)
                },
                onCancel: { model.cancel(id: item.id) },
                onReview: { newWindow in
                    model.selectedItemID = item.id
                    model.requestReview(itemID: item.id, newWindow: newWindow)
                },
                onReveal: { model.reveal(item) },
                onRemove: { model.remove(id: item.id) },
                onSelect: { model.selectedItemID = item.id }
            )
            if item.tracks.count >= 2 {
                ForEach(item.tracks) { track in
                    TrackSubrow(
                        track: track,
                        selected: model.selectedItemID == track.id,
                        summary: model.summary(forReview: track.id),
                        onReview: { newWindow in
                            model.selectedItemID = track.id
                            model.requestReview(itemID: track.id, newWindow: newWindow)
                        },
                        onReveal: { model.reveal(track: track, in: item) },
                        onRemove: { model.removeTrack(itemID: item.id, trackID: track.id) },
                        onSelect: { model.selectedItemID = track.id }
                    )
                }
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(model.settingsSummary)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .truncationMode(.middle)
                .accessibilityIdentifier("settingsSummary")
            if let line = model.batchLine {
                HStack(spacing: 6) {
                    Image(systemName: line.failed ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(line.failed ? Color.red : Color(nsColor: .systemGreen))
                    Text(line.text)
                        .font(.system(size: 12))
                        .foregroundStyle(.primary)
                        .accessibilityIdentifier("batchLine")
                }
            } else {
                Text(model.items.isEmpty ? "The .srt is written next to the file unless Settings says otherwise." : "Drop more files to add them.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay(alignment: .top) {
            Divider()
        }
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

/// The Settings toolbar button, drawn the same way as Open…, Cancel All, and Clear Finished.
///
/// The Settings scene opens with `openSettings`. The older `showSettingsWindow:`
/// action no longer does that.
private struct SettingsToolbarButton: View {
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Button("Settings…") {
            openSettings()
        }
    }
}

/// SwiftUI skips this body while Review, Cancel All, and Clear Finished
/// availability are unchanged. Cue ticks do not rebuild the focused actions.
/// `PGS2SRT_STABLE_COMMANDS=0` keeps the direct focused value instead.
private struct QueueCommandFocus: View, Equatable {
    nonisolated var inputs: QueueActionInputs
    var review: () -> Void
    var reviewNewWindow: () -> Void

    nonisolated static func == (lhs: QueueCommandFocus, rhs: QueueCommandFocus) -> Bool {
        !StableCommandFocus.shouldApply(previous: lhs.inputs, next: rhs.inputs)
    }

    var body: some View {
        let _ = IssueDiagnosticLog.recordQueueFocus(candidate: false, inputs: inputs)
        Color.clear
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .focusedSceneValue(\.queueActions, QueueActions(
                review: review,
                reviewNewWindow: reviewNewWindow,
                canReview: inputs.canReview
            ))
    }
}

/// File-level so the window claim can call it off the view's actor.
private func recordQueueWindowClaim(_ claim: UITestWindowClaim) {
    let hadWindow = claim.hadWindow
    let identifierChanged = claim.identifierChanged
    Task { @MainActor in
        IssueDiagnosticLog.recordWindowMarker(
            hadWindow: hadWindow,
            identifierChanged: identifierChanged
        )
    }
}

private struct QueueRow: View {
    let item: ConversionItem
    var selected: Bool
    var summary: ReviewRowSummary?
    var showTrackPicker: Bool
    var trackSelection: [Int]
    var onTrackSelection: ([Int]) -> Void
    var onTrackPickerDismiss: () -> Void
    var onCancel: () -> Void
    var onReview: (Bool) -> Void
    var onReveal: () -> Void
    var onRemove: () -> Void
    var onSelect: () -> Void
    @State private var hovered = false
    @State private var showTracks = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if !item.folder.isEmpty {
                        Text(item.folder)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(item.folder)
                    }
                }
                Spacer(minLength: 8)
                if showTrackPicker {
                    trackPicker
                }
                if item.tracks.count < 2 {
                    rowActions
                } else if item.status.isActive {
                    Button("Cancel", action: onCancel)
                        .controlSize(.small)
                }
            }
            if item.tracks.count >= 2 {
                rollupLine
                if case .extracting = item.status {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel("Extracting")
                }
            } else {
                statusLine
            }
            if item.tracks.count < 2 {
                if case let .converting(completed, total) = item.status {
                    progress(completed: completed, total: total)
                } else if case .extracting = item.status {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel("Extracting")
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(selected ? Color.accentColor.opacity(0.16) : (hovered ? Color.primary.opacity(0.08) : Color.clear))
        .background {
            RowHover(setHovered: { hovered = $0 })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            onSelect()
            if summary != nil && item.tracks.count < 2 {
                onReview(NSEvent.modifierFlags.contains(.option))
            }
        }
        .onTapGesture(count: 1) {
            onSelect()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("queueRow")
        .contextMenu {
            if summary != nil && item.tracks.count < 2 {
                Button("Review") { onReview(false) }
                Button("Review in New Window") { onReview(true) }
            }
            if item.tracks.count < 2 {
                if summary?.canReveal == true {
                    Button("Reveal in Finder", action: onReveal)
                } else if case .done = item.status {
                    Button("Reveal in Finder", action: onReveal)
                }
            }
            if item.status.isActive {
                Button("Cancel", action: onCancel)
            }
        }
    }

    @ViewBuilder
    private var trackPicker: some View {
        let total = item.listedTracks?.count ?? 0
        Button("Tracks: \(trackSelection.count) of \(total)") {
            showTracks = true
        }
        .controlSize(.small)
        .disabled(!item.status.isActive || isConverting)
        .popover(isPresented: $showTracks, arrowEdge: .bottom) {
            TrackPickerPopover(
                stem: MKVOutputName.stem(of: item.sourcePath),
                tracks: item.listedTracks ?? [],
                selection: Set(trackSelection),
                onSelection: { onTrackSelection(Array($0)) }
            )
        }
        .onChange(of: showTracks) { _, shown in
            if !shown {
                onTrackPickerDismiss()
            }
        }
    }

    private var isConverting: Bool {
        switch item.status {
        case .waiting:
            return false
        default:
            return true
        }
    }

    @ViewBuilder
    private var rowActions: some View {
        if item.status.isActive {
            Button("Cancel", action: onCancel)
                .controlSize(.small)
        } else if summary != nil {
            reviewButton
            Button("Reveal in Finder", action: onReveal)
                .controlSize(.small)
                .disabled(summary?.canReveal != true)
                .help(summary?.canReveal == true ? "Show the .srt in Finder" : "Save the .srt before revealing it in Finder")
        } else if case .done = item.status {
            Button("Reveal in Finder", action: onReveal)
                .controlSize(.small)
        }
        if item.status.isRemovable {
            removeButton
        }
    }

    private var rollupLine: some View {
        let pieces = TrackRollupText.pieces(for: item.tracks.map(\.status))
        return HStack(spacing: 0) {
            ForEach(Array(pieces.enumerated()), id: \.offset) { _, piece in
                Text(piece.text)
                    .foregroundStyle(piece.isFailure ? Color.red : Color.secondary)
            }
        }
        .font(.system(size: 13))
        .textSelection(.enabled)
    }

    @ViewBuilder
    private var reviewButton: some View {
        let action = { onReview(NSEvent.modifierFlags.contains(.option)) }
        if summary?.prominentReview == true {
            Button("Review", action: action)
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
        } else {
            Button("Review", action: action)
                .controlSize(.small)
        }
    }

    /// The slot stays in the row while the pointer is elsewhere, so Reveal in Finder does not move.
    private var removeButton: some View {
        Button(action: onRemove) {
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: 15))
                .foregroundStyle(.secondary)
                .frame(width: 18, height: 18)
        }
        .buttonStyle(.plain)
        .opacity(hovered ? 1 : 0)
        .accessibilityLabel("Remove")
        .accessibilityHidden(!hovered)
        .allowsHitTesting(hovered)
    }

    private var statusLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if isSkipped {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 12))
                    .foregroundStyle(WarningOrange.color)
                    .accessibilityHidden(true)
            }
            Text(linkedDetail)
                .font(.system(size: 13))
                .foregroundStyle(detailColor)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let badge = summary?.badge {
                HStack(spacing: 4) {
                    Image(systemName: "exclamationmark.triangle.fill")
                    Text(badge.label)
                }
                .font(.system(size: 13))
                .foregroundStyle(badgeColor(badge))
                .accessibilityLabel(badge.accessibilityLabel)
            }
        }
    }

    private func badgeColor(_ badge: ReviewProblemBadge) -> Color {
        switch badge {
        case .failed:
            return .red
        case .toCheck:
            return .orange
        }
    }

    /// The MKVToolNix download address is a link. Other status text stays plain.
    private var linkedDetail: AttributedString {
        let mutable = NSMutableAttributedString(string: detail)
        let nsRange = (detail as NSString).range(of: MKVCopy.downloadURL)
        if nsRange.location != NSNotFound, let url = URL(string: MKVCopy.downloadURL) {
            mutable.addAttributes([
                .link: url,
                .underlineStyle: NSUnderlineStyle.single.rawValue,
            ], range: nsRange)
        }
        return AttributedString(mutable)
    }

    private var detail: String {
        if let summary {
            return summary.statusText
        }
        switch item.status {
        case .waiting:
            if item.listedTracks?.count == 1 {
                let stem = MKVOutputName.stem(of: item.sourcePath)
                return "1 PGS track · saves \(stem).srt"
            }
            if item.listedTracks?.isEmpty == true {
                return MKVCopy.noPGS
            }
            return "Waiting"
        case .extracting:
            return "Extracting…"
        case let .converting(completed, total):
            if total > 0 { return "Converting" }
            return completed > 0 ? "Converting" : "Reading…"
        case let .done(cues, unrecognized, path):
            let name = (path as NSString).lastPathComponent
            let cueText = cues == 1 ? "1 cue" : "\(cues) cues"
            if unrecognized > 0 {
                let failed = unrecognized == 1 ? "1 [OCR failed]" : "\(unrecognized) [OCR failed]"
                return "Done · \(cueText) · \(failed) · \(name)"
            }
            return "Done · \(cueText) · \(name)"
        case let .awaitingReview(cues, _, _):
            let cueText = cues == 1 ? "1 cue" : "\(cues) cues"
            return "Ready to review · \(cueText) · not saved yet"
        case let .failed(message):
            return message
        case .cancelled:
            return "Cancelled"
        case let .skipped(message):
            return message
        }
    }

    private var detailColor: Color {
        switch item.status {
        case .failed:
            return .red
        case .done:
            if summary?.needsWriting == true { return .primary }
            return Color(nsColor: .systemGreen)
        case .awaitingReview:
            return .primary
        case .skipped:
            return WarningOrange.color
        default:
            return .secondary
        }
    }

    private var isSkipped: Bool {
        if case .skipped = item.status { return true }
        return false
    }

    @ViewBuilder
    private func progress(completed: Int, total: Int) -> some View {
        HStack(spacing: 8) {
            if total > 0 {
                ProgressView(value: Double(completed), total: Double(total))
                    .progressViewStyle(.linear)
                    .frame(maxWidth: .infinity, minHeight: 4, maxHeight: 4)
                    .accessibilityLabel("Progress")
                    .accessibilityValue("\(completed) of \(total)")
                Text("\(completed)/\(total)")
                    .font(.system(size: 13).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 72, alignment: .trailing)
            } else {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("Reading")
            }
        }
    }
}

private struct TrackSubrow: View {
    let track: ConversionTrack
    var selected: Bool
    var summary: ReviewRowSummary?
    var onReview: (Bool) -> Void
    var onReveal: () -> Void
    var onRemove: () -> Void
    var onSelect: () -> Void
    @State private var hovered = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(track.track.displayLanguage)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                if !secondary.isEmpty {
                    Text(secondary)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Spacer(minLength: 8)
            if isSkipped {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 12))
                    .foregroundStyle(WarningOrange.color)
                    .accessibilityHidden(true)
            }
            Text(statusText)
                .font(.system(size: 13))
                .foregroundStyle(trackStatusColor)
                .multilineTextAlignment(.trailing)
            if summary != nil {
                reviewButton
                Button("Reveal in Finder", action: onReveal)
                    .controlSize(.small)
                    .disabled(summary?.canReveal != true)
            } else if isDone {
                Button("Reveal in Finder", action: onReveal)
                    .controlSize(.small)
            }
            if track.status.isRemovable {
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)
                .opacity(hovered ? 1 : 0)
                .accessibilityLabel("Remove This Track")
                .help("Remove This Track")
                .frame(width: 18, height: 18)
            }
        }
        .padding(.leading, 44)
        .padding(.trailing, 16)
        .padding(.vertical, 8)
        .background(selected ? Color.accentColor.opacity(0.16) : (hovered ? Color.primary.opacity(0.08) : Color.clear))
        .background {
            RowHover(setHovered: { hovered = $0 })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            onSelect()
            if summary != nil {
                onReview(NSEvent.modifierFlags.contains(.option))
            }
        }
        .onTapGesture(count: 1) { onSelect() }
        .contextMenu {
            if summary != nil {
                Button("Review") { onReview(false) }
                Button("Review in New Window") { onReview(true) }
            }
            if summary?.canReveal == true || isDone {
                Button("Reveal in Finder", action: onReveal)
            }
            if track.status.isRemovable {
                Button("Remove This Track", action: onRemove)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var isDone: Bool {
        if case .done = track.status { return true }
        return false
    }

    private var isFailed: Bool {
        if case .failed = track.status { return true }
        return false
    }

    private var isSkipped: Bool {
        if case .skipped = track.status { return true }
        return false
    }

    private var trackStatusColor: Color {
        if isFailed { return .red }
        if isSkipped { return WarningOrange.color }
        return .secondary
    }

    private var secondary: String {
        var parts: [String] = []
        if track.track.forced { parts.append("Forced") }
        if track.track.isDefault { parts.append("Default") }
        let name = track.track.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { parts.append(name) }
        return parts.joined(separator: " · ")
    }

    private var statusText: String {
        if let summary, case .toCheck = summary.badge, isDone || isAwaitingReview {
            return summary.statusText
        }
        if case .awaitingReview = track.status {
            return "Ready to review · not saved yet"
        }
        if let summary, summary.needsWriting, isDone {
            return summary.statusText
        }
        return TrackStatusText.line(track.status)
    }

    private var isAwaitingReview: Bool {
        if case .awaitingReview = track.status { return true }
        return false
    }

    @ViewBuilder
    private var reviewButton: some View {
        let action = { onReview(NSEvent.modifierFlags.contains(.option)) }
        if summary?.prominentReview == true {
            Button("Review", action: action)
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
        } else {
            Button("Review", action: action)
                .controlSize(.small)
        }
    }
}

private struct TrackPickerPopover: View {
    var stem: String
    var tracks: [PGSSubtitleTrack]
    var selection: Set<Int>
    var onSelection: (Set<Int>) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(tracks) { track in
                Toggle(isOn: Binding(
                    get: { selection.contains(track.id) },
                    set: { checked in
                        var next = selection
                        if checked {
                            next.insert(track.id)
                        } else {
                            next.remove(track.id)
                        }
                        onSelection(next)
                    }
                )) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(track.displayLanguage)
                        Text(track.pickerDetail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.checkbox)
            }
            Text(MKVOutputName.savesLine(
                stem: stem,
                tracks: tracks.filter { selection.contains($0.id) }
            ))
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Select All") {
                    onSelection(Set(tracks.map(\.id)))
                }
                Button("Select None") {
                    onSelection([])
                }
            }
            .controlSize(.small)
        }
        .padding(12)
        .frame(width: 320)
    }
}

/// Pointer tracking for the row highlight and the remove button.
///
/// SwiftUI's `onHover` says the pointer left when it moves onto the button,
/// which hides that button before it can be clicked. A tracking area follows
/// the row's rectangle instead, including the button.
private struct RowHover: NSViewRepresentable {
    var setHovered: (Bool) -> Void

    func makeNSView(context: Context) -> RowHoverView {
        let view = RowHoverView()
        view.setHovered = setHovered
        return view
    }

    func updateNSView(_ view: RowHoverView, context: Context) {
        view.setHovered = setHovered
    }
}

@MainActor
private final class RowHoverView: NSView {
    var setHovered: (Bool) -> Void = { _ in }
    private var inside = false

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas {
            removeTrackingArea(area)
        }
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
        syncFromPointer(async: true)
    }

    override func mouseEntered(with event: NSEvent) {
        setInside(true, async: false)
    }

    override func mouseExited(with event: NSEvent) {
        setInside(false, async: false)
    }

    /// Scrolling moves the row under a still pointer, so check again after layout.
    /// The callback waits a turn so it does not change SwiftUI state during a view update.
    private func syncFromPointer(async: Bool) {
        guard let window, bounds.width > 0, bounds.height > 0 else { return }
        let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        setInside(bounds.contains(point), async: async)
    }

    private func setInside(_ now: Bool, async: Bool) {
        guard now != inside else { return }
        inside = now
        if async {
            let setHovered = self.setHovered
            DispatchQueue.main.async {
                setHovered(now)
            }
        } else {
            setHovered(now)
        }
    }
}
