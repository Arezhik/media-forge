import MediaForgeHostCore
import SwiftUI

struct PlaceholderDetailView: View {
    let module: HostModule

    var body: some View {
        VStack(spacing: 8) {
            Text(module.title)
                .font(.title)
            Text("Coming in a later phase.")
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
