import AppKit
import CueFluxUI
import Foundation
import MediaForgeHostCore
import MKVForgeUI

/// Owns both embedded models for the life of the process, and asks before quit
/// when either tool still has a running job.
@MainActor
final class MediaForgeAppDelegate: NSObject, NSApplicationDelegate {
    let embed = MKVToolsEmbedStore()

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let prompt = HostQuitGuard.shouldPromptBeforeQuit(
            mkvForgeJobRunning: embed.mkvForge.isJobRunning,
            cueFluxJobRunning: embed.cueFlux.isJobRunning
        )
        guard prompt else { return .terminateNow }

        let alert = NSAlert()
        alert.messageText = "A job is still running"
        alert.informativeText = "MKVForge or CueFlux is still working. Quitting stops that job."
        alert.addButton(withTitle: "Quit")
        alert.addButton(withTitle: "Cancel")
        let window = sender.keyWindow ?? sender.mainWindow ?? NSApp.keyWindow
        if let window, window.attachedSheet == nil {
            alert.beginSheetModal(for: window) { response in
                sender.reply(toApplicationShouldTerminate: response == .alertFirstButtonReturn)
            }
            return .terminateLater
        }
        return alert.runModal() == .alertFirstButtonReturn ? .terminateNow : .terminateCancel
    }
}

/// Host-owned MKVForge and CueFlux models. Switching modules does not replace them.
/// Each tool stores settings in a MediaForge suite, not in the standalone app defaults.
@MainActor
final class MKVToolsEmbedStore {
    let mkvForge: MKVForgeUI.AppModel
    let cueFlux: CueFluxUI.AppModel

    init() {
        let mkvDefaults = UserDefaults(suiteName: "com.arezhik.MediaForge.mkvforge") ?? .standard
        let cueDefaults = UserDefaults(suiteName: "com.arezhik.MediaForge.cueflux") ?? .standard
        mkvForge = MKVForgeUI.AppModel(defaults: mkvDefaults)
        cueFlux = CueFluxUI.AppModel(defaults: cueDefaults)
    }
}
