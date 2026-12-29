import AppKit
import CueFluxCore
import CueFluxUI
import Foundation
import UniformTypeIdentifiers

/// The prompt after an abnormal exit: an alert sheet on the main window (design contract v2).
/// Email Log is the default (Return), Not Now is the cancel (Esc), Show macOS Crash Reports is a link.
/// This `NSObject` delegate stays in the app target so a host that embeds CueFluxUI does not clash on the class name.
@MainActor
final class RelaunchPromptController: NSObject, NSSharingServiceDelegate, RelaunchPrompting {
    private static let crashReportsFailed = NSApplication.ModalResponse(rawValue: 9001)

    private let diagnosis: LaunchDiagnosis
    private weak var window: NSWindow?
    private let debugLog: () async -> String
    private let onResolved: (RelaunchResolution) -> Void
    private var alert: NSAlert?
    private var service: NSSharingService?
    private var temporaryZip: URL?
    private var pendingEntries: [ZipEntry] = []
    private(set) var isShowing = false

    init(
        diagnosis: LaunchDiagnosis,
        window: NSWindow?,
        debugLog: @escaping () async -> String,
        onResolved: @escaping (RelaunchResolution) -> Void
    ) {
        self.diagnosis = diagnosis
        self.window = window
        self.debugLog = debugLog
        self.onResolved = onResolved
        super.init()
    }

    func start() {
        isShowing = true
        Task { await present() }
    }

    private func present() async {
        let log = await debugLog()
        let entries = DiagnosticsBundle.entries(debugLog: log, previousRunFiles: diagnosis.files, date: Date())
        show(entries: entries)
    }

    private func show(entries: [ZipEntry]) {
        let available = !entries.isEmpty
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = RelaunchCopy.title(for: diagnosis.kind)
        alert.informativeText = RelaunchCopy.informative(for: diagnosis.kind, filesAvailable: available)
        let email = alert.addButton(withTitle: RelaunchCopy.emailTitle)
        let export = alert.addButton(withTitle: RelaunchCopy.exportTitle)
        let notNow = alert.addButton(withTitle: RelaunchCopy.notNowTitle)
        notNow.keyEquivalent = "\u{1b}"
        email.setAccessibilityIdentifier("cueflux.relaunchAlert.email")
        export.setAccessibilityIdentifier("cueflux.relaunchAlert.export")
        notNow.setAccessibilityIdentifier("cueflux.relaunchAlert.notNow")
        if !available {
            email.isEnabled = false
            export.isEnabled = false
            email.keyEquivalent = ""
        }
        alert.accessoryView = makeCrashReportsLink()
        alert.window.setAccessibilityIdentifier("cueflux.relaunchAlert")
        self.alert = alert
        let handler: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            self?.handle(response, entries: entries)
        }
        if let window {
            alert.beginSheetModal(for: window, completionHandler: handler)
        } else {
            handler(alert.runModal())
        }
    }

    private func makeCrashReportsLink() -> NSButton {
        let link = NSButton(title: "", target: self, action: #selector(showCrashReports(_:)))
        link.isBordered = false
        link.alignment = .left
        link.attributedTitle = NSAttributedString(
            string: RelaunchCopy.crashReportsTitle,
            attributes: [
                .foregroundColor: NSColor.linkColor,
                .underlineStyle: NSUnderlineStyle.single.rawValue,
                .font: NSFont.systemFont(ofSize: NSFont.systemFontSize),
            ]
        )
        link.sizeToFit()
        link.setAccessibilityIdentifier("cueflux.relaunchAlert.crashReports")
        link.setAccessibilityRole(.link)
        link.setAccessibilityLabel(RelaunchCopy.crashReportsTitle)
        return link
    }

    /// Opens Finder on the macOS crash reports. The prompt stays open; on failure it closes, a failure alert shows, then it returns.
    @objc private func showCrashReports(_ sender: Any?) {
        let folder = URL(fileURLWithPath: RealHome.path(), isDirectory: true)
            .appendingPathComponent("Library/Logs/DiagnosticReports", isDirectory: true)
        if NSWorkspace.shared.open(folder) { return }
        guard let alert else { return }
        if let window {
            window.endSheet(alert.window, returnCode: Self.crashReportsFailed)
        } else {
            NSApp.stopModal(withCode: Self.crashReportsFailed)
        }
    }

    private func handle(_ response: NSApplication.ModalResponse, entries: [ZipEntry]) {
        switch response {
        case .alertFirstButtonReturn:
            DispatchQueue.main.async { self.sendEmail(entries) }
        case .alertSecondButtonReturn:
            DispatchQueue.main.async { self.exportZip(entries, message: RelaunchCopy.exportPanelMessage) }
        case Self.crashReportsFailed:
            DispatchQueue.main.async {
                self.showFailure(
                    title: RelaunchCopy.crashReportsFailedTitle,
                    text: RelaunchCopy.crashReportsFailedText,
                    identifier: "cueflux.relaunchAlert.crashReportsFailedAlert"
                ) { self.show(entries: entries) }
            }
        default:
            finish(.notNow)
        }
    }

    private func writeTemporaryZip(_ entries: [ZipEntry]) -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(RelaunchCopy.zipFileName(on: Date()))
        do {
            try ZipArchive.data(for: entries).write(to: url, options: .atomic)
            temporaryZip = url
            return url
        } catch {
            return nil
        }
    }

    private func sendEmail(_ entries: [ZipEntry]) {
        pendingEntries = entries
        guard
            let url = writeTemporaryZip(entries),
            let service = NSSharingService(named: .composeEmail),
            service.canPerform(withItems: [url])
        else {
            exportZip(entries, message: RelaunchCopy.mailFallbackMessage)
            return
        }
        service.recipients = [RelaunchCopy.emailRecipient]
        service.subject = RelaunchCopy.emailSubject
        service.delegate = self
        self.service = service
        service.perform(withItems: [url])
    }

    func sharingService(_ sharingService: NSSharingService, didShareItems items: [Any]) {
        finish(.emailed)
    }

    func sharingService(_ sharingService: NSSharingService, didFailToShareItems items: [Any], error: Error) {
        if (error as NSError).code == CocoaError.userCancelled.rawValue {
            finish(.cancelled)
        } else {
            exportZip(pendingEntries, message: RelaunchCopy.mailFallbackMessage)
        }
    }

    /// Export… and the Mail fallback: one save panel, one zip.
    private func exportZip(_ entries: [ZipEntry], message: String) {
        let panel = NSSavePanel()
        panel.message = message
        panel.prompt = "Export"
        panel.allowedContentTypes = [.zip]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = RelaunchCopy.zipFileName(on: Date())
        panel.directoryURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        panel.setAccessibilityIdentifier("cueflux.relaunchAlert.savePanel")
        let done: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard let self else { return }
            guard response == .OK, let url = panel.url else {
                self.finish(.cancelled)
                return
            }
            do {
                try ZipArchive.data(for: entries).write(to: url, options: .atomic)
                self.finish(.exported)
            } catch {
                self.showFailure(
                    title: RelaunchCopy.exportFailedTitle,
                    text: RelaunchCopy.exportFailedText(
                        file: url.lastPathComponent,
                        folder: url.deletingLastPathComponent().lastPathComponent,
                        reason: error.localizedDescription
                    ),
                    identifier: "cueflux.relaunchAlert.exportFailedAlert"
                ) { self.finish(.failed) }
            }
        }
        if let window {
            panel.beginSheetModal(for: window, completionHandler: done)
        } else {
            done(panel.runModal())
        }
    }

    private func showFailure(title: String, text: String, identifier: String, then next: @escaping () -> Void) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: "OK").setAccessibilityIdentifier(identifier + ".ok")
        alert.window.setAccessibilityIdentifier(identifier)
        let done: (NSApplication.ModalResponse) -> Void = { _ in next() }
        if let window {
            alert.beginSheetModal(for: window, completionHandler: done)
        } else {
            done(alert.runModal())
        }
    }

    /// Cancelled and failed passes bring the prompt back; the rest clear the leftovers.
    private func finish(_ resolution: RelaunchResolution) {
        if let temporaryZip {
            try? FileManager.default.removeItem(at: temporaryZip)
            self.temporaryZip = nil
        }
        service = nil
        if resolution.showsPromptAgain {
            Task { await present() }
            return
        }
        isShowing = false
        onResolved(resolution)
    }
}
