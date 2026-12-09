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
        switch model?.activities[item.file.url.path] {
        case .waiting:
            return cuesStatusCell(
                text: "Waiting",
                glyphName: "cueflux-glyph-waiting",
                tint: secondaryTextColor(),
                accessibilityLabel: "Waiting",
                tooltip: "Waiting"
            )
        case let .optimizing(progress):
            return cuesProgressCell { $0.showOptimizing(progress) }
        case .verifying:
            return cuesProgressCell { $0.showVerifying() }
        case .optimized, .failed(_), nil:
            let status = item.file.status
            let tip = status.reasonText.map { "\(status.word): \($0)" } ?? status.word
            return cuesStatusCell(
                text: status.word,
                glyphName: cuesGlyphName(status),
                tint: cuesTint(status),
                accessibilityLabel: status.word,
                tooltip: tip
            )
        }
    }

    private func cuesStatusCell(
        text: String,
        glyphName: String,
        tint: NSColor,
        accessibilityLabel: String,
        tooltip: String
    ) -> NSView {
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
        let glyph = NSImage(named: glyphName)
        glyph?.isTemplate = true
        cell.imageView?.isHidden = false
        cell.imageView?.image = glyph
        cell.imageView?.contentTintColor = tint
        cell.textField?.stringValue = text
        cell.textField?.textColor = tint
        cell.textField?.font = NSFont.systemFont(ofSize: 13)
        cell.textField?.alignment = .left
        cell.toolTip = tooltip
        cell.textField?.toolTip = tooltip
        cell.setAccessibilityLabel(accessibilityLabel)
        return cell
    }

    private func cuesProgressCell(_ configure: (CuesProgressCell) -> Void) -> NSView {
        let id = NSUserInterfaceItemIdentifier("cueflux.table.cues.progress")
        let cell: CuesProgressCell
        if let reused = tableView.makeView(withIdentifier: id, owner: self) as? CuesProgressCell {
            cell = reused
        } else {
            cell = CuesProgressCell(frame: .zero)
            cell.identifier = id
        }
        configure(cell)
        return cell
    }

    private func secondaryTextColor() -> NSColor {
        NSColor(named: NSColor.Name("secondaryText")) ?? .labelColor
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

/// Optimizing and verifying cues row. Status words stay on `cueflux.table.cues`.
final class CuesProgressCell: NSTableCellView {
    private let bar = NSProgressIndicator()
    private let spinner = NSProgressIndicator()
    private let labelWidth: NSLayoutConstraint
    private let labelSlot: CGFloat
    private var wantsBarAnimation = false
    private var wantsSpinnerAnimation = false

    override init(frame frameRect: NSRect) {
        let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        let measured = ("Pass 9 of 9 · 100%" as NSString).size(withAttributes: [.font: font]).width
        let slot = CGFloat(ceil(Double(measured)))
        let field = NSTextField(labelWithString: "")
        field.translatesAutoresizingMaskIntoConstraints = false
        field.lineBreakMode = .byTruncatingTail
        field.maximumNumberOfLines = 1
        field.alignment = .left
        field.font = font
        field.textColor = .labelColor
        field.setAccessibilityIdentifier("cueflux.table.cues")
        field.setContentHuggingPriority(NSLayoutConstraint.Priority(rawValue: 750), for: .horizontal)
        field.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(rawValue: 749), for: .horizontal)
        let width = field.widthAnchor.constraint(equalToConstant: slot)
        width.priority = NSLayoutConstraint.Priority(rawValue: 750)
        labelWidth = width
        labelSlot = slot
        super.init(frame: frameRect)
        identifier = NSUserInterfaceItemIdentifier("cueflux.table.cues.progress")
        textField = field
        bar.translatesAutoresizingMaskIntoConstraints = false
        bar.style = .bar
        bar.controlSize = .mini
        bar.minValue = 0
        bar.maxValue = 1
        bar.isIndeterminate = false
        bar.doubleValue = 0
        bar.setAccessibilityElement(false)
        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        spinner.setAccessibilityElement(false)
        let spacer = NSView()
        spacer.translatesAutoresizingMaskIntoConstraints = false
        spacer.setContentHuggingPriority(NSLayoutConstraint.Priority(rawValue: 1), for: .horizontal)
        spacer.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(rawValue: 1), for: .horizontal)
        let stack = NSStackView(views: [field, bar, spinner, spacer])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 6
        stack.detachesHiddenViews = true
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            width,
            bar.widthAnchor.constraint(equalToConstant: 70),
            spinner.widthAnchor.constraint(equalToConstant: 16),
            spinner.heightAnchor.constraint(equalToConstant: 16),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        resetIndicators()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            bar.stopAnimation(nil)
            spinner.stopAnimation(nil)
            return
        }
        if wantsBarAnimation {
            bar.startAnimation(nil)
        }
        if wantsSpinnerAnimation {
            spinner.startAnimation(nil)
        }
    }

    func showOptimizing(_ progress: OptimizeProgress?) {
        resetIndicators()
        let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        textField?.font = font
        textField?.textColor = .labelColor
        textField?.alignment = .left
        labelWidth.constant = labelSlot
        labelWidth.priority = NSLayoutConstraint.Priority(rawValue: 750)
        bar.isHidden = false
        if let progress {
            textField?.stringValue = progress.rowLabel
            bar.isIndeterminate = false
            bar.doubleValue = progress.fraction
            let spoken = "Pass \(progress.pass) of \(progress.passCount), \(progress.overallPercent) percent"
            applyAccessibility(spoken, tooltip: progress.rowLabel)
        } else {
            textField?.stringValue = "Optimizing…"
            bar.isIndeterminate = true
            wantsBarAnimation = true
            bar.startAnimation(nil)
            applyAccessibility("Optimizing", tooltip: "Optimizing…")
        }
    }

    func showVerifying() {
        resetIndicators()
        textField?.font = NSFont.systemFont(ofSize: 13)
        textField?.textColor = .labelColor
        textField?.alignment = .left
        textField?.stringValue = "Verifying…"
        labelWidth.priority = NSLayoutConstraint.Priority(rawValue: 1)
        spinner.isHidden = false
        wantsSpinnerAnimation = true
        spinner.startAnimation(nil)
        applyAccessibility("Verifying", tooltip: "Verifying…")
    }

    private func resetIndicators() {
        wantsBarAnimation = false
        wantsSpinnerAnimation = false
        bar.stopAnimation(nil)
        spinner.stopAnimation(nil)
        bar.isIndeterminate = false
        bar.doubleValue = 0
        bar.isHidden = true
        spinner.isHidden = true
    }

    private func applyAccessibility(_ label: String, tooltip: String) {
        setAccessibilityLabel(label)
        textField?.setAccessibilityLabel(label)
        toolTip = tooltip
        textField?.toolTip = tooltip
    }
}
