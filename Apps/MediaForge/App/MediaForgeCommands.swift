import CueFluxUI
import MediaForgeHostCore
import MKVForgeCore
import MKVForgeUI
import SwiftUI

/// MKVForge menus inside the host. ⌘1 and ⌘2 stay on the sidebar, so Split and Remux
/// stay in the menu without those shortcuts. Standalone MKVForge is unchanged.
struct MKVForgeHostCommands: Commands {
    let model: MKVForgeUI.AppModel
    @ObservedObject var commands: MKVForgeUI.CommandState

    private var flags: MKVForgeCore.CommandFlags { commands.flags }

    var body: some Commands {
        CommandGroup(before: .toolbar) {
            Button("Split") {
                model.selectMode(.split)
            }
            .embeddedToolShortcut("1")
            .disabled(!flags.canSwitchMode || flags.mode == .split)

            Button("Remux") {
                model.selectMode(.remux)
            }
            .embeddedToolShortcut("2")
            .disabled(!flags.canSwitchMode || flags.mode == .remux)

            Divider()
        }

        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Select All Ready") {
                model.selectAllReady()
            }
            .disabled(!flags.canSelect)

            Button("Deselect All") {
                model.deselectAll()
            }
            .disabled(!flags.canSelect)
        }

        CommandMenu("Batch") {
            Button(flags.isScanning ? "Stop Scan" : "Scan") {
                if flags.isScanning {
                    model.stopScan()
                } else {
                    model.scan()
                }
            }
            .keyboardShortcut(flags.isScanning ? KeyboardShortcut.cancelAction : KeyboardShortcut("r", modifiers: .command))
            .disabled(!(flags.canScan || flags.isScanning))

            Divider()

            Button(flags.runTitle) {
                model.startRun()
            }
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(!flags.canRun)

            Button(flags.cancelTitle) {
                model.cancelBatch()
            }
            .keyboardShortcut(".", modifiers: .command)
            .disabled(!flags.canCancel)
        }

        CommandGroup(replacing: .help) {
            Button("Export Debug Log…") {
                model.exportDebugLog()
            }
        }
    }
}

/// CueFlux menus inside the host. ⌘2 stays on the sidebar, so Optimizable Only has no shortcut.
struct CueFluxHostCommands: Commands {
    let model: CueFluxUI.AppModel
    @ObservedObject var commands: CueFluxUI.CommandState

    private var flags: CueFluxUI.CommandFlags { commands.flags }

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("Choose Folder…") {
                model.chooseFolder()
            }
            .keyboardShortcut("o", modifiers: .command)
            .disabled(!flags.canChooseFolder)

            Button("Scan") {
                model.scan()
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(!flags.canScan)

            Button("Stop") {
                model.stopCurrent()
            }
            .keyboardShortcut(.cancelAction)
            .disabled(stopDisabled)

            Button("Optimize Selected…") {
                model.presentOptimizeSheet()
            }
            .keyboardShortcut("o", modifiers: [.command, .shift])
            .disabled(!flags.canOptimize)

            Divider()
            Button("Export CSV…") {
                model.exportCSV()
            }
            .keyboardShortcut("e", modifiers: [.command, .shift])
            .disabled(!flags.canExportCSV)
        }

        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Select All Optimizable") {
                model.selectAllOptimizable()
            }
            .disabled(!flags.canSelectAllOptimizable)
            Button("Deselect All") {
                model.deselectAll()
            }
            .disabled(!flags.canDeselectAll)
            Divider()
            Button("Copy Path") {
                model.copySelectedPaths()
            }
            .keyboardShortcut("c", modifiers: [.command, .option])
            .disabled(!flags.canCopyPath)
        }

        CommandGroup(before: .toolbar) {
            Toggle("Optimizable Only", isOn: Binding(
                get: { flags.optimizableOnly },
                set: { model.setOptimizableOnly($0) }
            ))
            .embeddedToolShortcut("2")
            .disabled(!flags.canFilter)
        }

        CommandGroup(after: .help) {
            Button("Export CueFlux Debug Log…") {
                model.exportDebugLog()
            }
            Button("Third-Party Licenses") {
                model.showLicenses()
            }
        }
    }

    private var stopDisabled: Bool {
        if flags.quitAlertVisible || flags.isStopping { return true }
        return !flags.isScanning && !flags.isOptimizing
    }
}

extension View {
    /// Drops ⌘1 and ⌘2 in the host. Other tool shortcuts stay.
    @ViewBuilder
    func embeddedToolShortcut(_ key: String, modifiers: EventModifiers = .command) -> some View {
        if HostMenuShortcutPolicy.allowsToolShortcut(key, embedded: true), let character = key.first {
            self.keyboardShortcut(KeyEquivalent(character), modifiers: modifiers)
        } else {
            self
        }
    }
}
