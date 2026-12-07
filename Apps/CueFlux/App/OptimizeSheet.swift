import CueFluxCore
import MediaUI
import SwiftUI

/// Confirm an optimize run. Core builds the rows; this view only shows them.
struct OptimizeSheet: View {
    @ObservedObject var model: AppModel
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        let content = model.sheetContent
        VStack(alignment: .leading, spacing: 16) {
            Text(content.title)
                .font(.title3.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Text(content.lead)
                .fixedSize(horizontal: false, vertical: true)
            detail(content)
            if content.showPlexFootnote {
                Text(OptimizeSheetContent.plexFootnote)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if content.showReplaceWarning {
                ReplaceWarningBox()
            }
            if content.showTrashWarning {
                TrashWarningBox()
            }
            if let error = content.spaceError {
                SpaceErrorBox(text: error)
            }
            SheetButtons(model: model, content: content)
        }
        .padding(20)
        .frame(width: 500, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("cueflux.optimizeSheet")
    }

    private func detail(_ content: OptimizeSheetContent) -> some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 12) {
            GridRow {
                rowLabel("Files")
                Text(filesValue(content))
                    .accessibilityIdentifier("cueflux.optimizeSheet.files")
            }
            ForEach(Array(content.drives.enumerated()), id: \.offset) { index, line in
                GridRow {
                    rowLabel(index == 0 ? "Space needed" : "")
                    SpaceLine(line: line)
                }
            }
            ForEach(Array(content.drives.enumerated()), id: \.offset) { index, line in
                GridRow {
                    rowLabel(index == 0 ? "Originals" : "")
                    OriginalsLine(line: line, change: { openSettings() })
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func rowLabel(_ title: String) -> some View {
        Text(title)
            .foregroundStyle(.secondary)
            .frame(width: 110, alignment: .trailing)
    }

    private func filesValue(_ content: OptimizeSheetContent) -> String {
        let size = FileSizeText.string(content.totalBytes)
        return "\(content.fileCount) checked · \(size) total"
    }
}

private struct SpaceLine: View {
    var line: OptimizeDriveLine

    var body: some View {
        labeled
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("cueflux.optimizeSheet.space")
    }

    @ViewBuilder
    private var labeled: some View {
        if let copy = line.spaceCopy {
            Label {
                Text(copy)
                    .foregroundStyle(WarningOrange.color)
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(WarningOrange.color)
                    .accessibilityHidden(true)
            }
        } else if line.enough {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text("About \(OptimizeSpace.about(line.neededBytes)) on “\(line.name)”")
                    Text(caption)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } icon: {
                Image(systemName: "checkmark.circle")
                    .foregroundStyle(.green)
                    .accessibilityHidden(true)
            }
        } else {
            Label {
                Text(shortfall)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "xmark.octagon.fill")
                    .foregroundStyle(.red)
                    .accessibilityHidden(true)
            }
        }
    }

    private var caption: String {
        let free = FileSizeText.string(line.freeBytes)
        return "Room for the largest file's temporary copy (one file at a time). \(free) free."
    }

    private var shortfall: String {
        let needed = OptimizeSpace.about(line.neededBytes)
        let free = FileSizeText.string(line.freeBytes)
        return "Not enough space · About \(needed) needed · \(free) free."
    }
}

private struct OriginalsLine: View {
    var line: OptimizeDriveLine
    var change: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(line.originalsTitle)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(line.originalsCaption)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if showsChange {
                    Button("Change…", action: change)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("cueflux.optimizeSheet.originals")
    }

    private var showsChange: Bool {
        line.originalsCaption == OptimizeSheetContent.originalsCaption
            || line.originalsCaption == OptimizeSheetContent.trashCaption
            || line.originalsCaption == OptimizeSheetContent.replaceCaption
    }
}

private struct ReplaceWarningBox: View {
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Color.red)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(OptimizeSheetContent.replaceWarning))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("cueflux.optimizeSheet.replaceWarning")
    }
}

private struct TrashWarningBox: View {
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(WarningOrange.color)
                .accessibilityHidden(true)
            Text("**Originals will go to the Trash.** Emptying the Trash deletes them for good.")
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(WarningOrange.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("cueflux.optimizeSheet.trashWarning")
    }
}

private struct SpaceErrorBox: View {
    var text: String

    var body: some View {
        Text(text)
            .foregroundStyle(.red)
            .fixedSize(horizontal: false, vertical: true)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct SheetButtons: View {
    @ObservedObject var model: AppModel
    var content: OptimizeSheetContent
    @FocusState private var cancelFocused: Bool

    var body: some View {
        HStack {
            Spacer(minLength: 0)
            Button("Cancel") {
                model.dismissOptimizeSheet()
            }
            .keyboardShortcut(.cancelAction)
            .focused($cancelFocused)
            .accessibilityIdentifier("cueflux.optimizeSheet.cancel")
            confirm
        }
        .defaultFocus($cancelFocused, content.isReplace)
    }

    /// Folder and Trash keep Return as the default, except while the button is blocked.
    /// Replace is destructive and is not the default, so Return does nothing.
    @ViewBuilder
    private var confirm: some View {
        if content.blocked || content.isReplace {
            confirmButton
        } else {
            confirmButton.keyboardShortcut(.defaultAction)
        }
    }

    @ViewBuilder
    private var confirmButton: some View {
        if content.isReplace {
            Button(content.confirmTitle, role: .destructive) {
                model.confirmOptimize()
            }
            .disabled(content.blocked)
            .accessibilityIdentifier("cueflux.optimizeSheet.confirm")
        } else {
            Button(content.confirmTitle) {
                model.confirmOptimize()
            }
            .disabled(content.blocked)
            .accessibilityIdentifier("cueflux.optimizeSheet.confirm")
        }
    }
}
