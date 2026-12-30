import MediaForgeHostCore
import SwiftUI

@main
struct MediaForgeApp: App {
    @NSApplicationDelegateAdaptor(MediaForgeAppDelegate.self) private var appDelegate
    @State private var host = HostState()

    var body: some Scene {
        Window("MediaForge", id: "main") {
            RootView(host: host, embed: appDelegate.embed)
                .frame(
                    minWidth: MKVToolsChrome.windowMinWidth,
                    minHeight: MKVToolsChrome.windowMinHeight
                )
        }
        .defaultSize(
            width: MKVToolsChrome.windowDefaultWidth,
            height: MKVToolsChrome.windowDefaultHeight
        )
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(after: .sidebar) {
                ForEach(HostModule.allCases) { module in
                    Button(module.title) {
                        host.selectedModule = module
                    }
                    .keyboardShortcut(KeyEquivalent(module.shortcutKey.first ?? Character("1")), modifiers: .command)
                }
            }
            MKVForgeHostCommands(
                model: appDelegate.embed.mkvForge,
                commands: appDelegate.embed.mkvForge.commands
            )
            CueFluxHostCommands(
                model: appDelegate.embed.cueFlux,
                commands: appDelegate.embed.cueFlux.commands
            )
        }

        Settings {
            SettingsView(host: host, embed: appDelegate.embed)
        }
    }
}
