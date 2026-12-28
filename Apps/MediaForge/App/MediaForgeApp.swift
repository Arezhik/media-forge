import MediaForgeHostCore
import SwiftUI

@main
struct MediaForgeApp: App {
    @State private var host = HostState()

    var body: some Scene {
        Window("MediaForge", id: "main") {
            RootView(host: host)
        }
        .defaultSize(width: 1140, height: 700)
        .commands {
            CommandGroup(after: .sidebar) {
                ForEach(HostModule.allCases) { module in
                    Button(module.title) {
                        host.selectedModule = module
                    }
                    .keyboardShortcut(KeyEquivalent(module.shortcutKey.first ?? Character("1")), modifiers: .command)
                }
            }
        }

        Settings {
            SettingsView()
        }
    }
}
