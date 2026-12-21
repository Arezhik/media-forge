import MediaUI
import SwiftUI
import UniformTypeIdentifiers

/// Scan Mode controls under the unified toolbar. 44 pt.
@MainActor
struct ScanActionBar: View {
    @ObservedObject var model: ScanModel

    var body: some View {
        HStack(spacing: 8) {
            Button(action: addFolder) {
                Label("Add Folder…", systemImage: "folder.badge.plus")
            }
            .accessibilityIdentifier("mkvtemper.scan.addFolder")
            .keyboardShortcut("o", modifiers: .command)

            Button(action: addFiles) {
                Label("Add Files…", systemImage: "doc.badge.plus")
            }
            .accessibilityIdentifier("mkvtemper.scan.addFiles")

            if model.isScanning {
                Button {
                    model.cancelScan()
                } label: {
                    Label("Stop", systemImage: "stop.fill")
                }
                .tint(.red)
                .accessibilityIdentifier("mkvtemper.scan.stop")
                .keyboardShortcut(".", modifiers: .command)
            } else {
                Button {
                    model.scanQueued()
                } label: {
                    Label("Scan", systemImage: "play.fill")
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.queuedPaths.isEmpty)
                .accessibilityIdentifier("mkvtemper.scan.start")
                .keyboardShortcut("r", modifiers: .command)
            }

            Menu {
                Button("JSON (*.mkvtemper-scan.json)") {
                    ScanExportActions.exportJSON(model)
                }
                Button("CSV") {
                    ScanExportActions.exportCSV(model)
                }
            } label: {
                Label("Export Scan…", systemImage: "square.and.arrow.up")
            }
            .accessibilityIdentifier("mkvtemper.scan.export")
            .keyboardShortcut("e", modifiers: .command)

            Button("Clear") {
                model.clearQueue()
            }
            .disabled(model.queuedPaths.isEmpty && model.rows.isEmpty && !model.isScanning)

            if !model.queuedPaths.isEmpty, !model.rows.isEmpty {
                Text("\(model.queuedPaths.count) queued")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            Spacer(minLength: 8)

            severityFilter
            progressReadout
        }
        .frame(height: 44)
        .padding(.horizontal, 12)
    }

    private var severityFilter: some View {
        Picker("Severity", selection: $model.severityFilter) {
            Text("All (\(model.rows.count))").tag(ScanModel.SeverityFilter.all)
            Text("Errors (\(model.badgeCount(.errors)))").tag(ScanModel.SeverityFilter.errors)
            Text("Warnings (\(model.badgeCount(.warnings)))").tag(ScanModel.SeverityFilter.warnings)
            Text("Valid (\(model.badgeCount(.valid)))").tag(ScanModel.SeverityFilter.valid)
            Text("Failed (\(model.badgeCount(.failed)))").tag(ScanModel.SeverityFilter.failed)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .accessibilityIdentifier("mkvtemper.scan.filter")
    }

    private var progressReadout: some View {
        HStack(spacing: 6) {
            ProgressView(value: model.progressFraction)
                .progressViewStyle(.linear)
                .frame(width: 110)
                .accessibilityIdentifier("mkvtemper.progress.bar")
                .accessibilityLabel("Scan progress")
                .accessibilityValue(model.progressVoiceOver)
            Text(model.progressLabel)
                .font(.system(.body, design: .monospaced))
                .monospacedDigit()
                .frame(width: 92, alignment: .trailing)
                .accessibilityIdentifier("mkvtemper.progress.label")
        }
    }

    private func addFolder() {
        guard let url = FilePanels.chooseFolder(
            title: "Add Folder",
            message: "Choose a folder of Matroska files to scan.",
            prompt: "Add"
        ) else { return }
        model.enqueueDrop([url])
    }

    private func addFiles() {
        let mkv = UTType(filenameExtension: "mkv")
        guard let urls = FilePanels.chooseFiles(
            title: "Add Files",
            message: "Choose Matroska files to scan.",
            prompt: "Add",
            canChooseDirectories: false,
            allowsMultipleSelection: true,
            allowedContentTypes: mkv.map { [$0] }
        ) else { return }
        model.enqueueDrop(urls)
    }
}

@MainActor
enum ScanExportActions {
    static func exportJSON(_ model: ScanModel) {
        write(model, kind: .json)
    }

    static func exportCSV(_ model: ScanModel) {
        write(model, kind: .csv)
    }

    private enum Kind {
        case json
        case csv
    }

    private static func write(_ model: ScanModel, kind: Kind) {
        let fileName: String
        let message: String
        let types: [UTType]
        let suffix: String
        switch kind {
        case .json:
            fileName = ScanModel.jsonExportFileName()
            message = "JSON (*.mkvtemper-scan.json)"
            types = [.json]
            suffix = ScanModel.jsonExportSuffix
        case .csv:
            fileName = ScanModel.csvExportFileName()
            message = "CSV"
            types = [.commaSeparatedText]
            suffix = ScanModel.csvExportSuffix
        }
        let options = DebugLogExport.SaveOptions(
            fileName: fileName,
            title: "Export Scan",
            prompt: "Export",
            message: message,
            allowedContentTypes: types
        )
        guard let url = DebugLogExport.chooseDestination(options) else { return }
        let destination = appendingManifestSuffix(suffix, to: url)
        do {
            switch kind {
            case .json:
                try model.exportJSON(to: destination)
            case .csv:
                try model.exportCSV(to: destination)
            }
        } catch {
            model.reportExportError(error)
        }
    }

    private static func appendingManifestSuffix(_ suffix: String, to url: URL) -> URL {
        if url.lastPathComponent.hasSuffix(suffix) { return url }
        return url.deletingLastPathComponent().appendingPathComponent(url.lastPathComponent + suffix)
    }
}

/// Empty queue. Drops land on the surrounding column; this view shows the prompt.
@MainActor
struct ScanDropZone: View {
    var targeted: Bool
    var queuedPaths: [String]

    var body: some View {
        VStack(spacing: 16) {
            ContentUnavailableView(
                "Drop Matroska Files",
                systemImage: "square.and.arrow.down",
                description: Text("Drop .mkv files or folders. Add Folder… and Add Files… queue inputs. Scan reads them one at a time.")
            )
            if !queuedPaths.isEmpty {
                queuedList
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay {
            if targeted {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.accentColor, lineWidth: 2)
                    .padding(8)
                    .allowsHitTesting(false)
            }
        }
    }

    private var queuedList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(queuedPaths, id: \.self) { path in
                    VStack(alignment: .leading, spacing: 0) {
                        Text((path as NSString).lastPathComponent)
                        Text(path)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .frame(maxWidth: 480, alignment: .leading)
        }
        .frame(maxHeight: 180)
    }
}
