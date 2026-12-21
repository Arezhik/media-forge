import SwiftUI

/// Phase 1 stand-in. Choosing Fix Mode does not write to media files.
@MainActor
struct FixModePlaceholder: View {
    var backToScan: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            ContentUnavailableView(
                ScanModel.fixModeNotice,
                systemImage: "wrench.and.screwdriver",
                description: Text("Scan Mode stays read-only. Repair ships in Phase 2.")
            )
            Button("Back to Scan Mode", action: backToScan)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
