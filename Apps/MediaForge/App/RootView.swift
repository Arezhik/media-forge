import MediaForgeHostCore
import SwiftUI

struct RootView: View {
    @Bindable var host: HostState
    var embed: MKVToolsEmbedStore

    private var moduleSelection: Binding<HostModule?> {
        Binding(
            get: { host.selectedModule },
            set: { newValue in
                if let newValue {
                    host.selectedModule = newValue
                }
            }
        )
    }

    var body: some View {
        NavigationSplitView {
            List(selection: moduleSelection) {
                ForEach(HostModule.allCases) { module in
                    Label(module.title, systemImage: module.symbolName)
                        .tag(module)
                }
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 216, max: 280)
        } detail: {
            detail
                .navigationTitle(host.selectedModule.title)
                .toolbar {
                    if host.selectedModule == .mkvTools {
                        ToolbarItem(placement: .principal) {
                            MKVToolsSelector(selection: submodeSelection)
                        }
                    }
                }
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch host.selectedModule {
        case .mkvTools:
            MKVToolsDetailView(host: host, embed: embed)
        case .subtitles, .rename:
            PlaceholderDetailView(module: host.selectedModule)
        }
    }

    private var submodeSelection: Binding<MKVToolsSubmode> {
        Binding(
            get: { host.mkvTools.selectedSubmode },
            set: { host.mkvTools.selectedSubmode = $0 }
        )
    }
}
