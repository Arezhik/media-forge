import AppKit
import CueFluxCore
import MediaUI
import SwiftUI

/// One General pane. Scanning, Originals, and Cancel.
/// Originals is `originalsMode` (`folder`, `trash`, or `replace`). Cancel uses `cancelFinishesCurrentFile`.
struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage(AppModel.cancelFinishesCurrentFileKey, store: UITestingLaunch.defaults)
    private var cancelFinishesCurrentFile = false
    /// Bumped when Replace is refused so the radio group redraws on the previous choice.
    @State private var selectionEpoch = 0
    /// Kept alive until the sheet closes. The alert callback only holds it weakly.
    @State private var replaceConfirmation: ReplaceConfirmation?

    var body: some View {
        Form {
            scanningSection
            optimizingSection
            cancelSection
        }
        .formStyle(.grouped)
        .frame(width: 500)
        .fixedSize(horizontal: false, vertical: true)
        .navigationTitle("General")
    }

    private var scanningSection: some View {
        Section {
            Toggle(isOn: scanChildFoldersBinding) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Scan child folders")
                    Text(Self.scanHelp)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .toggleStyle(.switch)
            .controlSize(.mini)
            .disabled(model.isScanning)
            .accessibilityIdentifier("cueflux.settings.scanChildFolders")
            .accessibilityLabel("Scan child folders")
            .accessibilityHint(Self.scanHelp)
        } header: {
            Text("Scanning")
                .textCase(nil)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var optimizingSection: some View {
        Section {
            OriginalsPicker(
                selection: originalsSelection,
                mode: model.originalsMode,
                epoch: selectionEpoch
            )
        } header: {
            Text("Optimizing")
                .textCase(nil)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var cancelSection: some View {
        Section {
            Toggle(isOn: $cancelFinishesCurrentFile) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Cancel finishes the current file first")
                    Text(Self.cancelHelp)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .toggleStyle(.switch)
            .controlSize(.mini)
            .accessibilityIdentifier("cueflux.settings.cancelFinishesCurrentFile")
            .accessibilityLabel("Cancel finishes the current file first")
            .accessibilityHint(Self.cancelHelp)
            .onChange(of: cancelFinishesCurrentFile) { _, on in
                Task { @MainActor in model.setCancelFinishesCurrentFile(on) }
            }
        } header: {
            Text("Cancel")
                .textCase(nil)
                .accessibilityAddTraits(.isHeader)
        }
    }

    /// Replace does not stick until the Settings sheet is confirmed. A saved Replace value never prompts.
    private var originalsSelection: Binding<OriginalsMode> {
        Binding(
            get: { model.originalsMode },
            set: { proposed in
                guard proposed != model.originalsMode else { return }
                if proposed == .replace {
                    selectionEpoch += 1
                    presentReplaceConfirmation()
                } else {
                    model.setOriginalsMode(proposed)
                }
            }
        )
    }

    private var scanChildFoldersBinding: Binding<Bool> {
        Binding(
            get: { model.scanChildFolders },
            set: { on in
                Task { @MainActor in model.setScanChildFolders(on) }
            }
        )
    }

    @MainActor
    private func presentReplaceConfirmation() {
        guard let window = settingsWindow() else { return }
        let confirmation = ReplaceConfirmation {
            model.setOriginalsMode(.replace)
        }
        replaceConfirmation = confirmation
        confirmation.present(on: window)
    }

    @MainActor
    private func settingsWindow() -> NSWindow? {
        let mainID = UITestingLaunch.mainWindowID
        if let key = NSApp.keyWindow, key.identifier?.rawValue != mainID {
            return key
        }
        return NSApp.windows.first { $0.isVisible && $0.identifier?.rawValue != mainID }
    }

    private static let scanHelp = "Includes .mkv files in folders inside the chosen folder. Hidden folders, packages and folders named Originals are always skipped."
    private static let cancelHelp = "Off: stop at once and delete the unfinished copy. On: finish the current file, then stop. Files that haven't started stay as they are either way."
}

/// Radio group for where optimized files leave the original.
private struct OriginalsPicker: View {
    var selection: Binding<OriginalsMode>
    var mode: OriginalsMode
    var epoch: Int

    var body: some View {
        Picker("Originals", selection: selection) {
            ForEach(OriginalsMode.userSelectable, id: \.self) { choice in
                OriginalsChoice(mode: choice, selected: mode == choice)
                    .tag(choice)
                    .accessibilityIdentifier("cueflux.settings.originals.\(choice.rawValue)")
            }
        }
        .pickerStyle(.radioGroup)
        .accessibilityIdentifier("cueflux.settings.originals")
        .accessibilityLabel("Originals")
        .id(epoch)
    }
}

private struct OriginalsChoice: View {
    var mode: OriginalsMode
    var selected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(mode.summaryText)
            Text(Self.caption(mode))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if selected {
                selectedNote
            }
        }
    }

    @ViewBuilder
    private var selectedNote: some View {
        switch mode {
        case .folder, .chosenFolder:
            EmptyView()
        case .trash:
            TrashSelectedNote()
        case .replace:
            ReplaceSelectedNote()
        }
    }

    private static func caption(_ mode: OriginalsMode) -> String {
        switch mode {
        case .folder:
            "Each original moves to an “Originals” folder next to it, and the optimized file takes its name and place. Plex shows Originals folders unless you exclude them in Plex."
        case .trash:
            "Originals go to the Trash. Drives with no Trash (many network and external drives) use an Originals folder instead."
        case .replace:
            "The optimized file overwrites the original."
        case .chosenFolder:
            ""
        }
    }
}

private struct TrashSelectedNote: View {
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(WarningOrange.color)
                .accessibilityHidden(true)
            Text("Emptying the Trash deletes the originals for good.")
                .font(.subheadline)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("cueflux.settings.trashWarning")
    }
}

private struct ReplaceSelectedNote: View {
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Color.red)
                .accessibilityHidden(true)
            Text("**No backup is kept.** The original can't be recovered once it's replaced. CueFlux checks that the Cues are at the front before it replaces a file; if the check fails, the original stays as it is.")
                .font(.subheadline)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("cueflux.settings.replaceWarning")
    }
}

/// Confirms Replace in place. Neither button is the default: Return does nothing, Esc cancels.
@MainActor
private final class ReplaceConfirmation {
    private let apply: () -> Void

    init(apply: @escaping () -> Void) {
        self.apply = apply
    }

    func present(on window: NSWindow) {
        guard window.attachedSheet == nil else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = Self.title
        alert.informativeText = Self.message
        alert.addButton(withTitle: "Use Replace in Place")
        alert.addButton(withTitle: "Cancel")
        alert.buttons[0].keyEquivalent = ""
        alert.buttons[1].keyEquivalent = "\u{1b}"
        alert.window.defaultButtonCell = nil
        alert.window.identifier = NSUserInterfaceItemIdentifier("cueflux.settings.replaceAlert")
        alert.buttons[0].setAccessibilityIdentifier("cueflux.settings.replaceAlert.confirm")
        alert.buttons[1].setAccessibilityIdentifier("cueflux.settings.replaceAlert.cancel")
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return }
            MainActor.assumeIsolated {
                self?.apply()
            }
        }
    }

    private static let title = "Replace originals without a backup?"
    private static let message = "With Replace in place, each optimized file overwrites its original and no backup is kept, so replaced originals can't be recovered. CueFlux checks that the Cues are at the front before it replaces a file, and leaves the original alone if the check fails."
}
