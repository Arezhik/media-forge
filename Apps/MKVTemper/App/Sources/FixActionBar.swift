import MKVTemperCore
import SwiftUI

/// Warm-amber Fix Mode bar: output location, scan import, stale re-validation, and fix progress.
@MainActor
struct FixActionBar: View {
    @ObservedObject var model: ScanModel
    let onChooseOutputFolder: () -> Void
    let onImportScan: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(Color.orange.opacity(0.85))
                .frame(height: 2)

            mainBar

            if showsContextStrip {
                contextStrip
            }
        }
    }

    private var showsContextStrip: Bool {
        model.loadedManifestName != nil
            || model.staleCount > 0
            || model.missingCount > 0
            || model.fixError != nil
    }

    private var outputButtonTitle: String {
        if let folder = model.outputFolderURL {
            "Output: \(folder.lastPathComponent)/"
        } else {
            "Output Folder…"
        }
    }

    private var mainBar: some View {
        HStack(spacing: 0) {
            HStack(spacing: 8) {
                Button(outputButtonTitle, systemImage: "folder", action: onChooseOutputFolder)
                    .disabled(model.saveNextToOriginal || model.isFixing)
                    .accessibilityIdentifier("mkvtemper.fix.outputPicker")

                Toggle("Save next to original", isOn: $model.saveNextToOriginal)
                    .toggleStyle(.checkbox)
                    .controlSize(.small)
                    .disabled(model.isFixing)
                    .accessibilityIdentifier("mkvtemper.fix.saveBesideToggle")

                Button("Import Scan…", systemImage: "square.and.arrow.down", action: onImportScan)
                    .disabled(model.isFixing || model.isScanning)
                    .accessibilityIdentifier("mkvtemper.fix.importScan")

                Button("Re-validate Stale (\(model.staleCount))", systemImage: "arrow.clockwise") {
                    model.revalidateStale()
                }
                .disabled(model.staleCount == 0 || model.isFixing || model.isScanning || model.isRevalidatingStale)
                .accessibilityIdentifier("mkvtemper.fix.revalidateStale")
            }

            Spacer(minLength: 12)

            HStack(spacing: 10) {
                if model.isFixing {
                    Button {
                        model.stopFix()
                    } label: {
                        Label("Stop", systemImage: "stop.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .accessibilityIdentifier("mkvtemper.fix.stop")
                } else {
                    Button {
                        model.startFixSelected()
                    } label: {
                        Label("Fix Selected", systemImage: "wrench.and.screwdriver.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(
                        model.checkedEligibleFixRows.isEmpty
                            || model.currentOutputMode == nil
                            || model.isScanning
                            || model.isRevalidatingStale
                    )
                    .accessibilityIdentifier("mkvtemper.fix.start")
                }

                progressGroup
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(minHeight: 44)
        .background(Color.orange.opacity(0.06))
    }

    private var progressGroup: some View {
        HStack(spacing: 8) {
            ProgressView(value: model.fixProgressFraction)
                .progressViewStyle(.linear)
                .frame(width: 110)
                .accessibilityIdentifier("mkvtemper.progress.bar")
                .accessibilityValue(model.fixProgressVoiceOver)

            Text(model.fixProgressLabel)
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 92, alignment: .trailing)
                .accessibilityIdentifier("mkvtemper.progress.label")
        }
    }

    private var contextStrip: some View {
        HStack(spacing: 12) {
            if let name = model.loadedManifestName {
                Text(name)
                    .lineLimit(1)
            }
            if model.staleCount > 0 {
                Text("Stale: \(model.staleCount)")
            }
            if model.missingCount > 0 {
                Text("Missing: \(model.missingCount)")
            }
            if let fixError = model.fixError {
                Text(fixError)
                    .foregroundStyle(.red)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .font(.caption)
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
        .background(Color.orange.opacity(0.10))
    }
}
