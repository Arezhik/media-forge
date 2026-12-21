import MediaUI
import SwiftUI

/// Shown when a scan finishes. Fix choices record a selection for Phase 2.
@MainActor
struct PostScanSheet: View {
    @ObservedObject var model: ScanModel
    @State private var showFormatChoice = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Scan Complete — Issues Found")
                .font(.title2)
            Text("Scan Mode made no changes to your files. Switch to Fix Mode to repair flagged files into your Output Folder without re-scanning.")
                .fixedSize(horizontal: false, vertical: true)
            if let notice = model.postScanNotice {
                Text(notice)
                    .font(.headline)
            }
            if let scanError = model.scanError {
                Text(scanError)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            summary
            buttons
        }
        .padding(20)
        .frame(width: 530)
        .presentationSizing(.fitted)
        .onChange(of: model.isRequestingExport) { _, wants in
            if wants {
                showFormatChoice = true
            }
        }
        .confirmationDialog("Export Scan…", isPresented: $showFormatChoice, titleVisibility: .visible) {
            Button("JSON (*.mkvtemper-scan.json)") {
                ScanExportActions.exportJSON(model)
            }
            Button("CSV") {
                ScanExportActions.exportCSV(model)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Choose a scan manifest format.")
        }
        .onChange(of: showFormatChoice) { _, open in
            if !open, model.isRequestingExport {
                model.finishExportRequest()
            }
        }
    }

    private var summary: some View {
        HStack(spacing: 8) {
            summaryCard(value: model.badgeCount(.errors), title: "Errors", tint: .red)
            summaryCard(value: model.badgeCount(.warnings), title: "Warnings", tint: WarningOrange.color)
            summaryCard(value: model.badgeCount(.valid), title: "Valid", tint: .green)
            if model.badgeCount(.failed) > 0 {
                summaryCard(value: model.badgeCount(.failed), title: "Failed", tint: .red)
            }
        }
    }

    private func summaryCard(value: Int, title: String, tint: Color) -> some View {
        VStack(spacing: 4) {
            Text("\(value)")
                .font(.title.monospacedDigit())
                .foregroundStyle(tint)
            Text(title)
                .font(.caption)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            Button("Export Scan…") {
                model.exportScan()
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("mkvtemper.postScanSheet.export")

            Spacer(minLength: 8)

            Button("Dismiss") {
                model.dismissPostScan()
            }
            .buttonStyle(.bordered)
            .keyboardShortcut(.cancelAction)
            .accessibilityIdentifier("mkvtemper.postScanSheet.dismiss")

            fixAllButton
            fixErrorsButton
        }
    }

    @ViewBuilder
    private var fixAllButton: some View {
        Button("Fix Errors + Warnings") {
            model.fixErrorsAndWarnings()
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("mkvtemper.postScanSheet.fixAll")
    }

    @ViewBuilder
    private var fixErrorsButton: some View {
        if model.badgeCount(.errors) > 0 {
            Button("Fix Errors Only") {
                model.fixErrorsOnly()
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
            .accessibilityIdentifier("mkvtemper.postScanSheet.fixErrors")
        } else {
            Button("Fix Errors Only") {
                model.fixErrorsOnly()
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("mkvtemper.postScanSheet.fixErrors")
        }
    }
}
