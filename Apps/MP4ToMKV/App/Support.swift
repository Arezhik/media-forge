import AppKit

/// Folder open panel for macOS 10.14. `NSOpenPanel` directory selection. No `UTType`.
enum FilePanels {
    static func chooseFolder(
        title: String,
        message: String,
        prompt: String,
        directoryURL: URL?,
        attachedTo window: NSWindow?,
        completion: @escaping (URL?) -> Void
    ) {
        let panel = NSOpenPanel()
        panel.title = title
        panel.message = message
        panel.prompt = prompt
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.directoryURL = directoryURL
        let finish: (NSApplication.ModalResponse) -> Void = { response in
            completion(response == .OK ? panel.url : nil)
        }
        if let window {
            panel.beginSheetModal(for: window, completionHandler: finish)
        } else {
            finish(panel.runModal())
        }
    }
}
