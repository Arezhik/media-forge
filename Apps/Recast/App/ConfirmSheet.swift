import AppKit
import SwiftUI

struct ConfirmSheet: View {
    var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable()
                    .frame(width: 48, height: 48)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    Text(model.confirmTitle)
                        .font(.system(size: 13, weight: .bold))
                        .accessibilityIdentifier("recast.confirmSheet.title")
                    Text("The files in the Target Files folder are renamed to the sorted names from the Source Names folder. The Source Names folder isn’t changed.")
                        .font(.system(size: 12))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack {
                Spacer()
                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("recast.confirmSheet.cancel")
                Button("Rename") {
                    model.rename()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("recast.confirmSheet.confirm")
            }
        }
        .padding(20)
        .frame(minWidth: 440)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recast.confirmSheet")
    }
}
