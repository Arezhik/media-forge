import MediaForgeHostCore
import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            moduleTab(HostModule.subtitles)
            moduleTab(HostModule.mkvTools)
            moduleTab(HostModule.rename)
        }
        .frame(width: 480, height: 280)
    }

    private func moduleTab(_ module: HostModule) -> some View {
        Form {
            Text("Coming in a later phase.")
        }
        .formStyle(.grouped)
        .tabItem {
            Label(module.title, systemImage: module.symbolName)
        }
    }
}
