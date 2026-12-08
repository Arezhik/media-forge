import SwiftUI

struct FolderPathButton: View {
    let title: String
    let placeholder: String
    let path: String?
    let labelID: String
    let buttonID: String
    let pathID: String
    let accessibilityName: String
    var disabled: Bool
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 15, weight: .bold))
                .padding(.leading, 6)
                .accessibilityIdentifier(labelID)
            Button(action: action) {
                HStack(spacing: 8) {
                    Image(systemName: "folder.fill")
                        .foregroundStyle(RecastChrome.folder(colorScheme))
                        .accessibilityHidden(true)
                    Text(path ?? placeholder)
                        .font(.system(size: 17))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(path == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                        .accessibilityIdentifier(pathID)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 12)
                .frame(height: 62)
                .frame(maxWidth: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color.primary.opacity(0.04))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(Color.primary.opacity(0.18), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .disabled(disabled)
            .accessibilityIdentifier(buttonID)
            .accessibilityLabel(accessibilityName)
            .accessibilityValue(path ?? "No folder chosen")
            .accessibilityHint("Opens a folder chooser.")
            .modifier(FullPathHelp(path: path))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct FullPathHelp: ViewModifier {
    var path: String?

    func body(content: Content) -> some View {
        if let path {
            content.help(path)
        } else {
            content
        }
    }
}
