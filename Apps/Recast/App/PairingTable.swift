import RecastCore
import SwiftUI

struct PairingTable: View {
    @Bindable var model: AppModel
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Group {
            if model.showsPlaceholder {
                Text("Pick both folders to preview renames")
                    .font(.system(size: 16))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityIdentifier("recast.table.placeholder")
            } else if model.showsRows {
                table
            } else {
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(Color.primary.opacity(0.18), lineWidth: 1)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recast.table")
        .accessibilityHint("Changes the display order only. The pairing doesn’t change.")
    }

    private var table: some View {
        Table(model.displayedRows, selection: $model.selection, sortOrder: $model.sortOrder) {
            TableColumn(Text("Current Name"), value: \.currentName) { row in
                Text(row.currentName)
                    .font(.system(size: 16))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(row.currentName)
                    .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                    .accessibilityIdentifier("recast.table.row")
                    .accessibilityLabel(rowLabel(row))
            }
            TableColumn(Text(verbatim: "")) { _ in
                Image(systemName: "arrow.right")
                    .foregroundStyle(RecastChrome.arrow(colorScheme))
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .accessibilityHidden(true)
                    .accessibilityIdentifier("recast.table.arrow")
            }
            .width(min: 52, ideal: 52, max: 52)
            TableColumn(Text("New Name")) { row in
                newName(row)
            }
        }
        .tableStyle(.inset(alternatesRowBackgrounds: false))
        .overlay(alignment: .topLeading) {
            Text(model.currentNameSortAnnouncement)
                .font(.system(size: 14, weight: .bold))
                .frame(width: 1, height: 1)
                .opacity(0.01)
                .accessibilityIdentifier("recast.table.header.current")
                .accessibilityLabel("Current Name, \(model.currentNameSortAnnouncement)")
                .accessibilityHint("Changes the display order only. The pairing doesn’t change.")
        }
    }

    private func newName(_ row: RenameRow) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(row.newName)
                .font(.system(size: 16))
                .lineLimit(1)
                .truncationMode(.middle)
                .help(row.newName)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("recast.table.new")
            if let clash = row.clash {
                HStack(spacing: 4) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(RecastChrome.failure(colorScheme))
                        .accessibilityHidden(true)
                    Text(clashReason(clash))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(RecastChrome.failure(colorScheme))
                        .lineLimit(1)
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("recast.table.clash")
                .accessibilityLabel("Clash: \(clashReason(clash))")
            }
        }
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
    }

    private func rowLabel(_ row: RenameRow) -> String {
        var text = "Current name \(row.currentName), new name \(row.newName)"
        if let clash = row.clash {
            text += ". Clash: \(clashReason(clash))"
        }
        return text
    }
}
