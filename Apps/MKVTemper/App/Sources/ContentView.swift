import SwiftUI
import MediaUI
import UniformTypeIdentifiers

/// Scan Mode workspace. Fix Mode shows the Phase 2 placeholder.
@MainActor
struct ContentView: View {
    static let windowID = "mkvtemper.window"

    @ObservedObject var model: ScanModel
    @State private var showInspector = true
    @State private var dropTargeted = false

    var body: some View {
        GeometryReader { proxy in
            let showsVerification = proxy.size.width >= 960
            VStack(spacing: 0) {
                if model.mode == .fix {
                    FixModePlaceholder {
                        model.mode = .scan
                    }
                } else {
                    scanColumn(showsVerification: showsVerification)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .inspector(isPresented: $showInspector) {
                InspectorPane(
                    row: model.mode == .scan ? model.inspectedRow : nil,
                    showsVerification: !showsVerification
                )
            }
            .inspectorColumnWidth(min: 300, ideal: 340, max: 440)
        }
        .toolbar { toolbarItems }
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted, perform: handleDrop)
        .sheet(isPresented: $model.isShowingPostScanSheet) {
            PostScanSheet(model: model)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(Self.windowID)
        .uiTestWindowID(Self.windowID)
    }

    private func scanColumn(showsVerification: Bool) -> some View {
        VStack(spacing: 0) {
            ScanActionBar(model: model)
            contextStrip
            if let notice = model.intakeNotices.first {
                Text(notice)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 4)
            }
            if let scanError = model.scanError, !model.isShowingPostScanSheet {
                Text(scanError)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 4)
            }
            if model.rows.isEmpty, !model.isScanning {
                ScanDropZone(targeted: dropTargeted, queuedPaths: model.queuedPaths)
            } else {
                ResultsTable(
                    rows: model.filteredRows,
                    selection: $model.selectedRowIDs,
                    showsVerification: showsVerification
                )
            }
        }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Color.accentColor, lineWidth: 2)
                    .padding(4)
                    .allowsHitTesting(false)
            }
        }
    }

    private var contextStrip: some View {
        HStack(spacing: 12) {
            Text("Flags: --details · Read-only structure check")
            Spacer(minLength: 8)
            Text("Serial scan (one file at a time)")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(height: 28)
        .padding(.horizontal, 12)
    }

    @ToolbarContentBuilder
    private var toolbarItems: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            modeBadge
        }
        ToolbarItem(placement: .principal) {
            modePicker
        }
        ToolbarItem(placement: .primaryAction) {
            inspectorToggle
        }
    }

    private var modeBadge: some View {
        let readOnly = model.mode == .scan
        let tint = readOnly ? Color.blue : WarningOrange.color
        return Text(readOnly ? "READ-ONLY" : "WRITE-CAPABLE")
            .font(.caption.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(tint.opacity(0.15), in: Capsule())
            .accessibilityIdentifier("mkvtemper.mode.badge")
    }

    private var modePicker: some View {
        Picker("Mode", selection: $model.mode) {
            Label("Scan Mode", systemImage: "magnifyingglass")
                .tag(ScanModel.Mode.scan)
            Label("Fix Mode", systemImage: "wrench.and.screwdriver")
                .tag(ScanModel.Mode.fix)
        }
        .pickerStyle(.segmented)
        .frame(maxWidth: 280)
        .accessibilityIdentifier("mkvtemper.mode.picker")
    }

    private var inspectorToggle: some View {
        Button {
            showInspector.toggle()
        } label: {
            Label("Inspector", systemImage: "sidebar.trailing")
                .labelStyle(.iconOnly)
        }
        .tint(showInspector ? Color.accentColor : nil)
        .keyboardShortcut("i", modifiers: [.command, .option])
        .help("Toggle Inspector")
        .accessibilityLabel("Inspector")
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard FileDrop.hasFileURL(providers) else { return false }
        Task { @MainActor in
            let urls = await FileDrop.loadFileURLs(from: providers)
            model.enqueueDrop(urls)
        }
        return true
    }
}
