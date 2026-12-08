import AppKit
import CueFluxMojaveCore

/// Confirm an optimize run. Core builds the rows; this sheet only shows them.
final class OptimizeSheetController: NSWindowController {
    private let model: AppModel
    private let cancelButton = NSButton(title: "Cancel", target: nil, action: nil)
    private let confirmButton = NSButton(title: "Optimize", target: nil, action: nil)
    private var replaceMode = false

    init(model: AppModel) {
        self.model = model
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 280),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.identifier = NSUserInterfaceItemIdentifier("cueflux.optimizeSheet")
        super.init(window: window)
        cancelButton.target = self
        cancelButton.action = #selector(cancel(_:))
        cancelButton.bezelStyle = .rounded
        cancelButton.keyEquivalent = "\u{1b}"
        cancelButton.setAccessibilityIdentifier("cueflux.optimizeSheet.cancel")
        confirmButton.target = self
        confirmButton.action = #selector(confirm(_:))
        confirmButton.bezelStyle = .rounded
        confirmButton.setAccessibilityIdentifier("cueflux.optimizeSheet.confirm")
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Rebuilds the 500 pt sheet from `model.sheetContent`.
    func reload() {
        guard let window else { return }
        let content = model.sheetContent
        replaceMode = content.isReplace
        let effect = NSVisualEffectView()
        effect.material = .sheet
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.setAccessibilityIdentifier("cueflux.optimizeSheet")
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .width
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(titleField(preferencesCopy(content.title)))
        stack.addArrangedSubview(bodyField(preferencesCopy(content.lead), size: 13, color: .labelColor))
        stack.addArrangedSubview(detailGrid(content))
        if content.showPlexFootnote {
            stack.addArrangedSubview(bodyField(preferencesCopy(OptimizeSheetContent.plexFootnote), size: 11, color: SheetPalette.secondary))
        }
        if content.showReplaceWarning {
            stack.addArrangedSubview(warningBox(
                markdown: preferencesCopy(OptimizeSheetContent.replaceWarning),
                tint: SheetPalette.failure,
                glyph: "cueflux-glyph-warning",
                identifier: "cueflux.optimizeSheet.replaceWarning"
            ))
        }
        if content.showTrashWarning {
            stack.addArrangedSubview(warningBox(
                markdown: "**Originals will go to the Trash.** Emptying the Trash deletes them for good.",
                tint: SheetPalette.warning,
                glyph: "cueflux-glyph-warning",
                identifier: "cueflux.optimizeSheet.trashWarning"
            ))
        }
        if let error = content.spaceError {
            stack.addArrangedSubview(warningBox(
                markdown: preferencesCopy(error),
                tint: SheetPalette.failure,
                glyph: "cueflux-glyph-failed",
                identifier: nil
            ))
        }
        stack.addArrangedSubview(buttonRow())
        configureButtons(content)
        effect.addSubview(stack)
        window.contentView = effect
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: effect.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: effect.trailingAnchor, constant: -20),
            stack.topAnchor.constraint(equalTo: effect.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(equalTo: effect.bottomAnchor, constant: -20),
            stack.widthAnchor.constraint(equalToConstant: 460),
        ])
        let height = stack.fittingSize.height + 40
        window.setContentSize(NSSize(width: 500, height: max(height, 180)))
        window.initialFirstResponder = content.isReplace ? cancelButton : confirmButton
    }

    /// Replace is destructive: Cancel starts as first responder so Return confirms nothing.
    func focusIfNeeded() {
        guard let window else { return }
        if replaceMode {
            window.makeFirstResponder(cancelButton)
        }
    }

    @objc private func cancel(_ sender: Any?) {
        model.showsOptimizeSheet = false
    }

    @objc private func confirm(_ sender: Any?) {
        model.confirmOptimize()
    }

    @objc private func openPreferences(_ sender: Any?) {
        NSApp.sendAction(#selector(AppDelegate.openPreferences(_:)), to: NSApp.delegate, from: sender)
    }

    private func configureButtons(_ content: OptimizeSheetContent) {
        let font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        let color: NSColor = content.isReplace ? SheetPalette.failure : .controlTextColor
        confirmButton.attributedTitle = NSAttributedString(
            string: content.confirmTitle,
            attributes: [.font: font, .foregroundColor: color]
        )
        confirmButton.isEnabled = !content.blocked
        if content.isReplace || content.blocked {
            confirmButton.keyEquivalent = ""
            window?.defaultButtonCell = nil
        } else {
            confirmButton.keyEquivalent = "\r"
            window?.defaultButtonCell = confirmButton.cell as? NSButtonCell
        }
    }

    private func buttonRow() -> NSView {
        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 12
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        row.addArrangedSubview(spacer)
        row.addArrangedSubview(cancelButton)
        row.addArrangedSubview(confirmButton)
        row.widthAnchor.constraint(equalToConstant: 460).isActive = true
        return row
    }

    private func titleField(_ text: String) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = NSFont.systemFont(ofSize: 15, weight: .semibold)
        field.textColor = .labelColor
        field.setAccessibilityRole(.heading)
        return field
    }

    private func bodyField(_ text: String, size: CGFloat, color: NSColor) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: text)
        field.font = NSFont.systemFont(ofSize: size)
        field.textColor = color
        field.preferredMaxLayoutWidth = 460
        return field
    }

    /// "Settings" in the shared copy is "Preferences" in this fork.
    private func preferencesCopy(_ text: String) -> String {
        text.replacingOccurrences(of: "Settings", with: "Preferences")
    }

    private func detailGrid(_ content: OptimizeSheetContent) -> NSGridView {
        let grid = NSGridView()
        grid.rowSpacing = 12
        grid.columnSpacing = 16
        grid.setContentHuggingPriority(.defaultLow, for: .horizontal)
        addGridRow(grid, label: "Files:", value: filesValue(content), identifier: "cueflux.optimizeSheet.files")
        for (index, line) in content.drives.enumerated() {
            addGridRow(
                grid,
                label: index == 0 ? "Space needed:" : "",
                value: spaceValue(line),
                identifier: "cueflux.optimizeSheet.space"
            )
        }
        for (index, line) in content.drives.enumerated() {
            addGridRow(
                grid,
                label: index == 0 ? "Originals:" : "",
                value: originalsValue(line),
                identifier: "cueflux.optimizeSheet.originals"
            )
        }
        if grid.numberOfColumns > 1 {
            grid.column(at: 0).xPlacement = .trailing
            grid.column(at: 0).width = 110
            grid.column(at: 1).xPlacement = .fill
        }
        return grid
    }

    private func addGridRow(_ grid: NSGridView, label: String, value: NSView, identifier: String) {
        let labelField = NSTextField(labelWithString: label)
        labelField.font = NSFont.systemFont(ofSize: 13)
        labelField.textColor = SheetPalette.secondary
        labelField.alignment = .right
        value.setAccessibilityIdentifier(identifier)
        let row = grid.addRow(with: [labelField, value])
        row.rowAlignment = .firstBaseline
        row.yPlacement = .none
    }

    private func filesValue(_ content: OptimizeSheetContent) -> NSTextField {
        let size = FileSizeText.string(content.totalBytes)
        let field = NSTextField(labelWithString: "\(content.fileCount) checked · \(size) total")
        field.font = NSFont.systemFont(ofSize: 13)
        return field
    }

    private func spaceValue(_ line: OptimizeDriveLine) -> NSView {
        if let copy = line.spaceCopy {
            return iconLine(glyph: "cueflux-glyph-warning", tint: SheetPalette.warning, text: preferencesCopy(copy), textColor: SheetPalette.warning, caption: nil)
        }
        if line.enough {
            let about = "About \(OptimizeSpace.about(line.neededBytes)) on “\(line.name)”"
            let free = FileSizeText.string(line.freeBytes)
            let caption = "Room for the largest file's temporary copy (one file at a time). \(free) free."
            return iconLine(glyph: "cueflux-glyph-front", tint: .systemGreen, text: about, textColor: .labelColor, caption: caption)
        }
        let needed = OptimizeSpace.about(line.neededBytes)
        let free = FileSizeText.string(line.freeBytes)
        let shortfall = "Not enough space · About \(needed) needed · \(free) free."
        return iconLine(glyph: "cueflux-glyph-failed", tint: SheetPalette.failure, text: shortfall, textColor: SheetPalette.failure, caption: nil)
    }

    private func originalsValue(_ line: OptimizeDriveLine) -> NSView {
        let column = NSStackView()
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 2
        let title = NSTextField(labelWithString: preferencesCopy(line.originalsTitle))
        title.font = NSFont.systemFont(ofSize: 13)
        column.addArrangedSubview(title)
        let captionRow = NSStackView()
        captionRow.orientation = .horizontal
        captionRow.alignment = .firstBaseline
        captionRow.spacing = 8
        let caption = bodyField(preferencesCopy(line.originalsCaption), size: 11, color: SheetPalette.secondary)
        captionRow.addArrangedSubview(caption)
        if showsChange(line.originalsCaption) {
            let change = NSButton(title: "Change…", target: self, action: #selector(openPreferences(_:)))
            change.bezelStyle = .rounded
            change.controlSize = .small
            captionRow.addArrangedSubview(change)
        }
        column.addArrangedSubview(captionRow)
        return column
    }

    private func iconLine(glyph: String, tint: NSColor, text: String, textColor: NSColor, caption: String?) -> NSView {
        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .firstBaseline
        row.spacing = 6
        let imageView = NSImageView()
        let image = NSImage(named: NSImage.Name(glyph))
        image?.isTemplate = true
        imageView.image = image
        imageView.contentTintColor = tint
        imageView.imageScaling = .scaleProportionallyDown
        imageView.setAccessibilityElement(false)
        imageView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            imageView.widthAnchor.constraint(equalToConstant: 16),
            imageView.heightAnchor.constraint(equalToConstant: 16),
        ])
        row.addArrangedSubview(imageView)
        let column = NSStackView()
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 2
        let label = bodyField(text, size: 13, color: textColor)
        column.addArrangedSubview(label)
        if let caption {
            column.addArrangedSubview(bodyField(caption, size: 11, color: SheetPalette.secondary))
        }
        row.addArrangedSubview(column)
        return row
    }

    private func warningBox(markdown: String, tint: NSColor, glyph: String, identifier: String?) -> NSView {
        let box = NSBox()
        box.boxType = .custom
        box.titlePosition = .noTitle
        box.cornerRadius = 8
        box.borderWidth = 1
        box.fillColor = tint.withAlphaComponent(0.12)
        box.borderColor = tint.withAlphaComponent(0.35)
        if let identifier {
            box.setAccessibilityIdentifier(identifier)
        }
        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .firstBaseline
        row.spacing = 8
        let imageView = NSImageView()
        let image = NSImage(named: NSImage.Name(glyph))
        image?.isTemplate = true
        imageView.image = image
        imageView.contentTintColor = tint
        imageView.imageScaling = .scaleProportionallyDown
        imageView.setAccessibilityElement(false)
        imageView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            imageView.widthAnchor.constraint(equalToConstant: 16),
            imageView.heightAnchor.constraint(equalToConstant: 16),
        ])
        row.addArrangedSubview(imageView)
        row.addArrangedSubview(markdownField(markdown))
        box.contentView = padded(row, inset: 10)
        box.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return box
    }

    private func markdownField(_ text: String) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: "")
        field.preferredMaxLayoutWidth = 400
        field.attributedStringValue = boldMarkdown(text, size: 13, color: .labelColor)
        return field
    }

    private func boldMarkdown(_ text: String, size: CGFloat, color: NSColor) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let base: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: size),
            .foregroundColor: color,
        ]
        let bold: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: size, weight: .bold),
            .foregroundColor: color,
        ]
        var rest = text
        while let start = rest.range(of: "**") {
            result.append(NSAttributedString(string: String(rest[..<start.lowerBound]), attributes: base))
            rest = String(rest[start.upperBound...])
            if let end = rest.range(of: "**") {
                result.append(NSAttributedString(string: String(rest[..<end.lowerBound]), attributes: bold))
                rest = String(rest[end.upperBound...])
            }
        }
        result.append(NSAttributedString(string: rest, attributes: base))
        return result
    }

    private func padded(_ view: NSView, inset: CGFloat) -> NSView {
        let wrap = NSView()
        view.translatesAutoresizingMaskIntoConstraints = false
        wrap.addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: wrap.leadingAnchor, constant: inset),
            view.trailingAnchor.constraint(equalTo: wrap.trailingAnchor, constant: -inset),
            view.topAnchor.constraint(equalTo: wrap.topAnchor, constant: inset),
            view.bottomAnchor.constraint(equalTo: wrap.bottomAnchor, constant: -inset),
        ])
        return wrap
    }

    private func showsChange(_ caption: String) -> Bool {
        caption == OptimizeSheetContent.originalsCaption
            || caption == OptimizeSheetContent.trashCaption
            || caption == OptimizeSheetContent.replaceCaption
    }
}

private enum SheetPalette {
    static var secondary: NSColor { NSColor(named: NSColor.Name("secondaryText")) ?? .secondaryLabelColor }
    static var warning: NSColor { NSColor(named: NSColor.Name("warningOrange")) ?? .systemOrange }
    static var failure: NSColor { NSColor(named: NSColor.Name("failureRed")) ?? .systemRed }
}
