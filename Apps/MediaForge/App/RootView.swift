import MediaForgeHostCore
import SwiftUI

struct RootView: View {
    @Bindable var host: HostState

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
            PlaceholderDetailView(module: host.selectedModule)
                .navigationTitle(host.selectedModule.title)
        }
    }
}
