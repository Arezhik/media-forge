import AppKit
import CueFluxMojaveCore
import Darwin
import Foundation

/// Finder reveal for the Mojave fork. macOS 10.14 `NSWorkspace.selectFile`.
enum Reveal {
    static func selectFile(path: String) {
        _ = NSWorkspace.shared.selectFile(path, inFileViewerRootedAtPath: "")
    }

    static func selectFolder(path: String) {
        _ = NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: path)
    }
}

enum FileSizeText {
    static func string(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
}

enum AppVersion {
    static var marketing: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
    }

    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
    }
}

enum DebugMachine {
    static func environment(settings: String) -> DebugEnvironment {
        let architecture = processArchitecture
        let rosetta = runningUnderRosetta
        return DebugEnvironment(
            appVersion: AppVersion.marketing,
            appBuild: AppVersion.build,
            operatingSystem: ProcessInfo.processInfo.operatingSystemVersionString,
            model: modelIdentifier,
            chip: DebugChip.label(architecture: architecture, runningUnderRosetta: rosetta),
            architecture: architecture,
            runningUnderRosetta: rosetta,
            facts: [],
            settings: settings
        )
    }

    private static var processArchitecture: String {
        #if arch(arm64)
        return "arm64"
        #elseif arch(x86_64)
        return "x86_64"
        #else
        return "unknown"
        #endif
    }

    /// `sysctl.proc_translated` is 1 when an Intel slice is running on Apple silicon.
    private static var runningUnderRosetta: Bool {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        let result = sysctlbyname("sysctl.proc_translated", &value, &size, nil, 0)
        return result == 0 && value == 1
    }

    private static var modelIdentifier: String {
        sysctlString("hw.model") ?? sysctlString("hw.machine") ?? "unknown"
    }

    private static func sysctlString(_ name: String) -> String? {
        var size = 0
        if sysctlbyname(name, nil, &size, nil, 0) != 0 || size <= 1 {
            return nil
        }
        var buffer = [CChar](repeating: 0, count: size)
        let status = buffer.withUnsafeMutableBufferPointer { pointer -> Int32 in
            guard let base = pointer.baseAddress else { return -1 }
            return sysctlbyname(name, base, &size, nil, 0)
        }
        guard status == 0 else { return nil }
        return String(cString: buffer)
    }
}

/// Writes the debug log to the Desktop, then confirms. A save panel is the fallback.
enum DebugLogExporter {
    static func write(text: String, fileName: String) {
        let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        if let desktop {
            let url = desktop.appendingPathComponent(fileName)
            do {
                try text.write(to: url, atomically: true, encoding: .utf8)
                confirm(url: url, onDesktop: true)
                return
            } catch {
                saveElsewhere(text: text, fileName: fileName, desktopError: error)
                return
            }
        }
        saveElsewhere(text: text, fileName: fileName, desktopError: CocoaError(.fileWriteUnknown))
    }

    private static func saveElsewhere(text: String, fileName: String, desktopError: Error) {
        let message = "The Desktop copy failed (\(reason(desktopError))). Choose where to save the log."
        guard let url = chooseDestination(fileName: fileName, message: message) else { return }
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            confirm(url: url, onDesktop: false)
        } catch {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Couldn't export the debug log"
            alert.informativeText = reason(error)
            alert.addButton(withTitle: "OK")
            alert.runModal()
        }
    }

    /// macOS 10.14 save panel. `allowedFileTypes` is the 10.14 API (`UTType` is not).
    private static func chooseDestination(fileName: String, message: String) -> URL? {
        let panel = NSSavePanel()
        panel.allowedFileTypes = ["txt"]
        panel.nameFieldStringValue = fileName
        panel.title = "Export Debug Log"
        panel.prompt = "Export"
        panel.message = message
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }

    private static func confirm(url: URL, onDesktop: Bool) {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "Debug log saved"
        if onDesktop {
            alert.informativeText = "Saved on the Desktop as \(url.lastPathComponent)."
        } else {
            alert.informativeText = "Saved as \(url.lastPathComponent)."
        }
        alert.addButton(withTitle: "Reveal in Finder")
        alert.addButton(withTitle: "OK")
        if alert.buttons.count > 1 {
            alert.buttons[1].keyEquivalent = "\u{1b}"
        }
        if alert.runModal() == .alertFirstButtonReturn {
            Reveal.selectFile(path: url.path)
        }
    }

    private static func reason(_ error: Error) -> String {
        let text = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "The file could not be written." }
        return trimmed
    }
}

/// Folder open panel for macOS 10.14. Replaces the MediaUI helper the modern app uses.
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
