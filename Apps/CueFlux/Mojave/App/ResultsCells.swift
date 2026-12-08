import AppKit
import CueFluxMojaveCore

extension ResultsTableController {
    func checkboxCell(_ item: ScanRow, row: Int) -> NSView {
        let id = NSUserInterfaceItemIdentifier("cueflux.table.checkbox")
        let button: NSButton
        if let existing = tableView.makeView(withIdentifier: id, owner: self) as? NSButton {
            button = existing
        } else {
            button = NSButton(checkboxWithTitle: "", target: self, action: #selector(rowCheckClick(_:)))
            button.identifier = id
            button.setAccessibilityIdentifier("cueflux.table.checkbox")
            button.title = ""
        }
        button.tag = row
        let checked = model?.checks.isChecked(item.file) == true
        button.state = checked ? .on : .off
        button.isEnabled = item.file.isOptimizable && model?.isBusy != true
        button.setAccessibilityLabel("Include \(item.file.name)")
        return button
    }

    @objc func rowCheckClick(_ sender: NSButton) {
        guard let item = visibleRow(sender.tag) else { return }
        model?.setChecked(path: item.file.url.path, sender.state == .on)
    }

    func labelCell(
        identifier: String,
        text: String,
        alignment: NSTextAlignment,
        tooltip: String?,
        monospaced: Bool,
        secondary: Bool
    ) -> NSTableCellView {
        let id = NSUserInterfaceItemIdentifier(identifier)
        let cell: NSTableCellView
        if let reused = tableView.makeView(withIdentifier: id, owner: self) as? NSTableCellView {
            cell = reused
        } else {
            cell = NSTableCellView(frame: .zero)
            cell.identifier = id
            let field = NSTextField(labelWithString: "")
            field.translatesAutoresizingMaskIntoConstraints = false
            field.lineBreakMode = .byTruncatingMiddle
            field.maximumNumberOfLines = 1
            field.setAccessibilityIdentifier(identifier)
            cell.addSubview(field)
            cell.textField = field
            NSLayoutConstraint.activate([
                field.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
                field.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2),
                field.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            ])
        }
        let field = cell.textField
        field?.stringValue = text
        field?.alignment = alignment
        field?.toolTip = tooltip
        cell.toolTip = tooltip
        if monospaced {
            field?.font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        } else {
            field?.font = NSFont.systemFont(ofSize: 13)
        }
        if secondary {
            field?.textColor = NSColor(named: NSColor.Name("secondaryText")) ?? .labelColor
        } else {
            field?.textColor = .labelColor
        }
        return cell
    }

    func cuesCell(_ item: ScanRow, row: Int) -> NSView {
        _ = row
        let id = NSUserInterfaceItemIdentifier("cueflux.table.cues")
        let cell: NSTableCellView
        if let reused = tableView.makeView(withIdentifier: id, owner: self) as? NSTableCellView {
            cell = reused
        } else {
            cell = NSTableCellView(frame: .zero)
            cell.identifier = id
            let image = NSImageView()
            image.translatesAutoresizingMaskIntoConstraints = false
            image.imageScaling = .scaleProportionallyUpOrDown
            image.setAccessibilityElement(false)
            let field = NSTextField(labelWithString: "")
            field.translatesAutoresizingMaskIntoConstraints = false
            field.lineBreakMode = .byTruncatingTail
            field.maximumNumberOfLines = 1
            field.font = NSFont.systemFont(ofSize: 13)
            field.setAccessibilityIdentifier("cueflux.table.cues")
            cell.addSubview(image)
            cell.addSubview(field)
            cell.imageView = image
            cell.textField = field
            NSLayoutConstraint.activate([
                image.leadingAnchor.constraint(equalTo: cell.leadingAnchor),
                image.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                image.widthAnchor.constraint(equalToConstant: 13),
                image.heightAnchor.constraint(equalToConstant: 13),
                field.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 4),
                field.trailingAnchor.constraint(equalTo: cell.trailingAnchor),
                field.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            ])
        }
        let status = item.file.status
        let glyph = NSImage(named: cuesGlyphName(status))
        glyph?.isTemplate = true
        cell.imageView?.image = glyph
        let tint = cuesTint(status)
        cell.imageView?.contentTintColor = tint
        cell.textField?.stringValue = status.word
        cell.textField?.textColor = tint
        let tip = status.reasonText.map { "\(status.word): \($0)" } ?? status.word
        cell.toolTip = tip
        cell.textField?.toolTip = tip
        return cell
    }

    private func cuesGlyphName(_ status: CuesStatus) -> String {
        switch status {
        case .front: return "cueflux-glyph-front"
        case .end: return "cueflux-glyph-end"
        case .missing: return "cueflux-glyph-missing"
        case .corrupt: return "cueflux-glyph-corrupt"
        case .unreadable: return "cueflux-glyph-unreadable"
        }
    }

    private func cuesTint(_ status: CuesStatus) -> NSColor {
        switch status {
        case .front:
            return .systemGreen
        case .end, .missing, .corrupt, .unreadable:
            return NSColor(named: NSColor.Name("warningOrange")) ?? .labelColor
        }
    }
}
