import AppKit
import SwiftUI

struct ContentView: View {
    @Bindable var model: AppModel
    @Environment(\.undoManager) private var undoManager

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 20) {
                HStack(alignment: .top, spacing: 20) {
                    FolderPathButton(
                        title: "Source Names",
                        placeholder: "Choose Source Folder…",
                        path: model.sourceURL?.path,
                        labelID: "recast.source.label",
                        buttonID: "recast.source.button",
                        pathID: "recast.source.path",
                        accessibilityName: "Source Names folder",
                        disabled: model.isRenaming,
                        action: { model.chooseSource() }
                    )
                    FolderPathButton(
                        title: "Target Files",
                        placeholder: "Choose Target Folder…",
                        path: model.targetURL?.path,
                        labelID: "recast.target.label",
                        buttonID: "recast.target.button",
                        pathID: "recast.target.path",
                        accessibilityName: "Target Files folder",
                        disabled: model.isRenaming,
                        action: { model.chooseTarget() }
                    )
                }
                if let banner = model.banner {
                    BannerView(banner: banner, model: model)
                }
                PairingTable(model: model)
            }
            .padding(.horizontal, 24)
            .padding(.top, 24)

            bottomBar
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            FrameAutosave(name: "recast.main")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recast.window")
        .uiTestWindowID(UITestingLaunch.mainWindowID)
        .onAppear {
            model.attachUndoManager(undoManager)
        }
        .onChange(of: undoManagerIdentity) { _, _ in
            model.attachUndoManager(undoManager)
        }
        .sheet(isPresented: $model.confirmPresented) {
            ConfirmSheet(model: model)
        }
    }

    private var undoManagerIdentity: ObjectIdentifier? {
        undoManager.map(ObjectIdentifier.init)
    }

    private var bottomBar: some View {
        VStack(spacing: 0) {
            Divider()
            HStack {
                Spacer()
                Button(action: { model.requestRename() }) {
                    HStack(spacing: 8) {
                        if model.isRenaming {
                            ProgressView()
                                .controlSize(.small)
                        }
                        Text("Rename…")
                            .font(.system(size: 16, weight: .semibold))
                    }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!model.canRename)
                .accessibilityIdentifier("recast.rename")
                .accessibilityLabel("Rename")
                .accessibilityHint("Opens a confirmation.")
                .accessibilityValue(model.renameDisabledReason ?? "")
            }
            .padding(.horizontal, 24)
            .frame(maxHeight: .infinity)
        }
        .frame(height: 86)
    }
}

private struct FrameAutosave: NSViewRepresentable {
    var name: String

    func makeNSView(context: Context) -> FrameAutosaveView {
        let view = FrameAutosaveView()
        view.name = name
        return view
    }

    func updateNSView(_ view: FrameAutosaveView, context: Context) {
        view.name = name
        view.apply()
    }
}

private final class FrameAutosaveView: NSView {
    var name = ""

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        apply()
    }

    func apply() {
        guard let window, !name.isEmpty else { return }
        window.setFrameAutosaveName(name)
    }
}
