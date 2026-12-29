import CueFluxUI
import MediaForgeHostCore
import MKVForgeUI
import SwiftUI

struct SettingsView: View {
    @Bindable var host: HostState
    var embed: MKVToolsEmbedStore

    var body: some View {
        TabView {
            moduleTab(HostModule.subtitles)
            moduleTab(HostModule.mkvTools)
            moduleTab(HostModule.rename)
        }
        .frame(width: 640, height: 520)
    }

    @ViewBuilder
    private func moduleTab(_ module: HostModule) -> some View {
        Group {
            if module == .mkvTools {
                mkvToolsSettings
            } else {
                Form {
                    Text("Coming in a later phase.")
                }
                .formStyle(.grouped)
            }
        }
        .tabItem {
            Label(module.title, systemImage: module.symbolName)
        }
    }

    private var mkvToolsSettings: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Tool", selection: submodeSelection) {
                Text("MKVForge").tag(MKVToolsSubmode.mkvForge)
                Text("CueFlux").tag(MKVToolsSubmode.cueFlux)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityLabel("MKV Tools settings")
            .padding(.horizontal, 20)
            .padding(.top, 12)

            switch host.mkvTools.selectedSubmode {
            case .mkvForge:
                MKVForgeUI.SettingsView()
                    .environmentObject(embed.mkvForge)
            case .cueFlux:
                CueFluxUI.SettingsView()
                    .environmentObject(embed.cueFlux)
            }
        }
    }

    private var submodeSelection: Binding<MKVToolsSubmode> {
        Binding(
            get: { host.mkvTools.selectedSubmode },
            set: { host.mkvTools.selectedSubmode = $0 }
        )
    }
}
