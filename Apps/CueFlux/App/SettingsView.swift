import SwiftUI

/// One General pane. Phase 1 shows Scanning only. Scan child folders starts on.
struct SettingsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Form {
            Section {
                Toggle(isOn: scanChildFoldersBinding) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Scan child folders")
                        Text(Self.help)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.switch)
                .disabled(model.isScanning)
                .accessibilityIdentifier("cueflux.settings.scanChildFolders")
                .accessibilityLabel("Scan child folders")
                .accessibilityHint(Self.help)
            } header: {
                Text("Scanning")
                    .textCase(nil)
                    .accessibilityAddTraits(.isHeader)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .navigationTitle("General")
    }

    private var scanChildFoldersBinding: Binding<Bool> {
        Binding(
            get: { model.scanChildFolders },
            set: { on in
                Task { @MainActor in model.setScanChildFolders(on) }
            }
        )
    }

    private static let help = "Includes .mkv files in folders inside the chosen folder. Hidden folders, packages and folders named Originals are always skipped."
}
