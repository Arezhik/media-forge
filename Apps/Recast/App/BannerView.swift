import SwiftUI

struct BannerView: View {
    let banner: AppModel.Banner
    var model: AppModel

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: banner.glyph)
                .foregroundStyle(glyphColor)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(banner.title)
                    .font(.system(size: 13, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
                if let detail = banner.detail {
                    Text(detail)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            if banner.showsRescan {
                Button("Rescan") {
                    model.rescan()
                }
                .accessibilityIdentifier("recast.banner.rescan")
            }
            if banner.showsUndo {
                Button("Undo") {
                    model.undo()
                }
                .accessibilityIdentifier("recast.banner.undo")
                .accessibilityLabel("Undo")
                .accessibilityHint("Puts the original names back.")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(RecastChrome.bannerFill(green: banner.isGreen, scheme: colorScheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(glyphColor.opacity(0.55), lineWidth: contrast == .increased ? 2 : 1)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(banner.accessibilityID)
        .accessibilityLabel(banner.accessibilityText)
        .onAppear {
            announce()
        }
    }

    private var glyphColor: Color {
        banner.isGreen ? RecastChrome.success(colorScheme) : RecastChrome.failure(colorScheme)
    }

    private func announce() {
        let text = banner.accessibilityText
        Task {
            await AccessibilityNotification.Announcement(text).post()
        }
    }
}
