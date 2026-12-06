import MediaUI
import SwiftUI

/// One General pane. Scanning, Optimizing, and Cancel. The two Phase 2 switches
/// use the AppStorage keys `moveOriginalsToTrash` and `cancelFinishesCurrentFile`.
struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage(AppModel.moveOriginalsToTrashKey, store: UITestingLaunch.defaults)
    private var moveOriginalsToTrash = false
    @AppStorage(AppModel.cancelFinishesCurrentFileKey, store: UITestingLaunch.defaults)
    private var cancelFinishesCurrentFile = false

    var body: some View {
        Form {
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

            Section {
                Toggle(isOn: $moveOriginalsToTrash) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Move originals to Trash")
                        trashHelp
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.mini)
                .accessibilityIdentifier("cueflux.settings.moveOriginalsToTrash")
                .accessibilityLabel("Move originals to Trash")
                .accessibilityHint(moveOriginalsToTrash ? Self.trashOn : Self.trashOff)
                .onChange(of: moveOriginalsToTrash) { _, on in
                    Task { @MainActor in model.setMoveOriginalsToTrash(on) }
                }
            } header: {
                Text("Optimizing")
                    .textCase(nil)
                    .accessibilityAddTraits(.isHeader)
            }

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
        .formStyle(.grouped)
        .frame(width: 500)
        .fixedSize(horizontal: false, vertical: true)
        .navigationTitle("General")
    }

    @ViewBuilder
    private var trashHelp: some View {
        if moveOriginalsToTrash {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(WarningOrange.color)
                    .accessibilityHidden(true)
                Text(Self.trashOn)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("cueflux.settings.trashWarning")
        } else {
            Text(Self.trashOff)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var scanChildFoldersBinding: Binding<Bool> {
        Binding(
            get: { model.scanChildFolders },
            set: { on in
                Task { @MainActor in model.setScanChildFolders(on) }
            }
        )
    }

    private static let scanHelp = "Includes .mkv files in folders inside the chosen folder. Hidden folders, packages and folders named Originals are always skipped."
    private static let trashOff = "Off: each original moves to an Originals folder next to it, and the optimized file takes its name and place. Plex shows Originals folders unless you exclude them in Plex."
    private static let trashOn = "Originals go to the Trash instead of an Originals folder. Emptying the Trash deletes them for good. Drives with no Trash (many network and external drives) keep using an Originals folder."
    private static let cancelHelp = "Off: stop at once and delete the unfinished copy. On: finish the current file, then stop. Files that haven't started stay as they are either way."
}
