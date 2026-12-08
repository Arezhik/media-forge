import AppKit
import CueFluxMojaveCore

/// One pane: Scanning, Originals, and Cancel. Changes apply immediately.
final class PreferencesWindowController: NSWindowController {
    private let model: AppModel
    private var chained = false
    private let grid = NSGridView()
    private let scanCheck = NSButton(checkboxWithTitle: "Scan child folders", target: nil, action: nil)
    private let cancelCheck = NSButton(checkboxWithTitle: "Cancel finishes the current file first", target: nil, action: nil)
    private var radios: [OriginalsMode: NSButton] = [:]
    private var trashNote: NSView = NSView()
    private let replaceBox = NSBox()

    init(model: AppModel) {
        self.model = model
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 540, height: 420),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "CueFlux Preferences"
        window.identifier = NSUserInterfaceItemIdentifier("cueflux.settings")
        super.init(window: window)
        window.standardWindowButton(.miniaturizeButton)?.isEnabled = false
        window.standardWindowButton(.zoomButton)?.isEnabled = false
        build()
        window.setContentSize(NSSize(width: 540, height: 420))
        window.center()
        window.setFrameAutosaveName("CueFluxPreferences")
        applyModel()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func showWindow(_ sender: Any?) {
        if !chained {
            let existing = model.onChange
            model.onChange = { [weak self] in
                existing?()
                DispatchQueue.main.async { self?.applyModel() }
            }
            chained = true
        }
        super.showWindow(sender)
        applyModel()
    }

    private func build() {
        scanCheck.target = self
        scanCheck.action = #selector(scanChanged(_:))
        scanCheck.setAccessibilityIdentifier("cueflux.settings.scanChildFolders")
        scanCheck.setAccessibilityLabel("Scan child folders")
        scanCheck.setAccessibilityHelp(Self.scanHelp)
        cancelCheck.target = self
        cancelCheck.action = #selector(cancelChanged(_:))
        cancelCheck.setAccessibilityLabel("Cancel finishes the current file first")
        cancelCheck.setAccessibilityHelp(Self.cancelHelp)

        grid.rowSpacing = 12
        grid.columnSpacing = 12
        grid.translatesAutoresizingMaskIntoConstraints = false
        addRow("Scanning:", control: labeledColumn(scanCheck, help: Self.scanHelp))
        addSeparator()
        addRow("Originals:", control: originalsColumn())
        addSeparator()
        addRow("Cancel:", control: labeledColumn(cancelCheck, help: Self.cancelHelp))
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 0).width = 96
        grid.column(at: 1).xPlacement = .fill

        let root = NSView()
        root.addSubview(grid)
        NSLayoutConstraint.activate([
            grid.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            grid.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            grid.topAnchor.constraint(equalTo: root.topAnchor, constant: 20),
            grid.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -20),
            grid.widthAnchor.constraint(equalToConstant: 500),
        ])
        window?.contentView = root
    }

    private func addRow(_ title: String, control: NSView) {
        let label = NSTextField(labelWithString: title)
        label.font = NSFont.systemFont(ofSize: 13)
        label.alignment = .right
        let row = grid.addRow(with: [label, control])
        row.rowAlignment = .firstBaseline
        row.topPadding = 4
    }

    private func addSeparator() {
        let line = NSBox()
        line.boxType = .separator
        let row = grid.addRow(with: [line, NSView()])
        row.mergeCells(in: NSRange(location: 0, length: 2))
    }

    private func labeledColumn(_ control: NSView, help: String) -> NSView {
        let column = NSStackView()
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 2
        column.addArrangedSubview(control)
        column.addArrangedSubview(indented(helpField(help)))
        return column
    }

    private func originalsColumn() -> NSView {
        let column = NSStackView()
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 8
        column.detachesHiddenViews = true
        column.setAccessibilityIdentifier("cueflux.settings.originals")
        column.setAccessibilityLabel("Originals")
        addChoice(column, mode: .folder, caption: Self.folderCaption)
        addChoice(column, mode: .trash, caption: Self.trashCaption, extra: trashWarning())
        addChoice(column, mode: .replace, caption: Self.replaceCaption, extra: replaceWarning())
        return column
    }

    private func addChoice(_ column: NSStackView, mode: OriginalsMode, caption: String, extra: NSView? = nil) {
        let radio = NSButton(radioButtonWithTitle: mode.summaryText, target: self, action: #selector(originalsChanged(_:)))
        radio.setAccessibilityIdentifier("cueflux.settings.originals.\(mode.rawValue)")
        radios[mode] = radio
        column.addArrangedSubview(radio)
        column.addArrangedSubview(indented(helpField(caption)))
        if let extra {
            column.addArrangedSubview(indented(extra))
        }
    }

    private func trashWarning() -> NSView {
        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .firstBaseline
        row.spacing = 6
        row.setAccessibilityIdentifier("cueflux.settings.trashWarning")
        row.addArrangedSubview(glyph("cueflux-glyph-warning", tint: PrefPalette.warning))
        let text = NSTextField(wrappingLabelWithString: "Emptying the Trash deletes the originals for good.")
        text.font = NSFont.systemFont(ofSize: 13)
        text.preferredMaxLayoutWidth = 340
        row.addArrangedSubview(text)
        trashNote = row
        return row
    }

    private func replaceWarning() -> NSView {
        replaceBox.boxType = .custom
        replaceBox.titlePosition = .noTitle
        replaceBox.cornerRadius = 8
        replaceBox.borderWidth = 1
        replaceBox.fillColor = PrefPalette.failure.withAlphaComponent(0.12)
        replaceBox.borderColor = PrefPalette.failure.withAlphaComponent(0.35)
        replaceBox.setAccessibilityIdentifier("cueflux.settings.replaceWarning")
        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .firstBaseline
        row.spacing = 6
        row.translatesAutoresizingMaskIntoConstraints = false
        row.addArrangedSubview(glyph("cueflux-glyph-warning", tint: PrefPalette.failure))
        let text = NSTextField(wrappingLabelWithString: "")
        text.preferredMaxLayoutWidth = 320
        text.attributedStringValue = boldNote(Self.replaceNote)
        row.addArrangedSubview(text)
        replaceBox.contentView?.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: replaceBox.contentView!.leadingAnchor, constant: 10),
            row.trailingAnchor.constraint(equalTo: replaceBox.contentView!.trailingAnchor, constant: -10),
            row.topAnchor.constraint(equalTo: replaceBox.contentView!.topAnchor, constant: 10),
            row.bottomAnchor.constraint(equalTo: replaceBox.contentView!.bottomAnchor, constant: -10),
        ])
        return replaceBox
    }

    private func helpField(_ text: String) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: text)
        field.font = NSFont.systemFont(ofSize: 11)
        field.textColor = PrefPalette.secondary
        field.preferredMaxLayoutWidth = 352
        return field
    }

    private func indented(_ view: NSView) -> NSView {
        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .firstBaseline
        row.spacing = 0
        let pad = NSView()
        pad.translatesAutoresizingMaskIntoConstraints = false
        pad.widthAnchor.constraint(equalToConstant: 20).isActive = true
        row.addArrangedSubview(pad)
        row.addArrangedSubview(view)
        return row
    }

    private func glyph(_ name: String, tint: NSColor) -> NSImageView {
        let imageView = NSImageView()
        let image = NSImage(named: NSImage.Name(name))
        image?.isTemplate = true
        imageView.image = image
        imageView.contentTintColor = tint
        imageView.setAccessibilityElement(false)
        imageView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            imageView.widthAnchor.constraint(equalToConstant: 16),
            imageView.heightAnchor.constraint(equalToConstant: 16),
        ])
        return imageView
    }

    private func boldNote(_ text: String) -> NSAttributedString {
        let base: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13),
            .foregroundColor: NSColor.labelColor,
        ]
        let bold: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .bold),
            .foregroundColor: NSColor.labelColor,
        ]
        let result = NSMutableAttributedString()
        let parts = text.components(separatedBy: "**")
        for (index, part) in parts.enumerated() {
            result.append(NSAttributedString(string: part, attributes: index % 2 == 1 ? bold : base))
        }
        return result
    }

    private func applyModel() {
        scanCheck.state = model.scanChildFolders ? .on : .off
        scanCheck.isEnabled = !model.isScanning
        cancelCheck.state = model.cancelFinishesCurrentFile ? .on : .off
        for (mode, radio) in radios {
            radio.state = mode == model.originalsMode ? .on : .off
        }
        trashNote.superview?.isHidden = model.originalsMode != .trash
        replaceBox.superview?.isHidden = model.originalsMode != .replace
        fit()
    }

    private func fit() {
        guard let window, let content = window.contentView else { return }
        content.layoutSubtreeIfNeeded()
        let height = max(grid.fittingSize.height + 40, 220)
        let frameSize = window.frameRect(forContentRect: NSRect(x: 0, y: 0, width: 540, height: height)).size
        var frame = window.frame
        frame.origin.y += frame.size.height - frameSize.height
        frame.size = frameSize
        window.setFrame(frame, display: true, animate: false)
    }

    @objc private func scanChanged(_ sender: NSButton) {
        model.setScanChildFolders(sender.state == .on)
        applyModel()
    }

    @objc private func cancelChanged(_ sender: NSButton) {
        model.setCancelFinishesCurrentFile(sender.state == .on)
        applyModel()
    }

    /// Replace stays on the previous choice until the confirmation sheet says yes.
    @objc private func originalsChanged(_ sender: NSButton) {
        guard let mode = radios.first(where: { $0.value === sender })?.key else { return }
        if mode == .replace, model.originalsMode != .replace {
            applyModel()
            presentReplaceAlert()
            return
        }
        model.setOriginalsMode(mode)
        applyModel()
    }

    private func presentReplaceAlert() {
        guard let window, window.attachedSheet == nil else { return }
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = Self.replaceTitle
        alert.informativeText = Self.replaceMessage
        alert.addButton(withTitle: "Use Replace in Place")
        alert.addButton(withTitle: "Cancel")
        alert.buttons[0].keyEquivalent = ""
        alert.buttons[1].keyEquivalent = "\u{1b}"
        alert.window.defaultButtonCell = nil
        alert.window.identifier = NSUserInterfaceItemIdentifier("cueflux.settings.replaceAlert")
        alert.window.contentView?.setAccessibilityIdentifier("cueflux.settings.replaceAlert")
        alert.buttons[0].setAccessibilityIdentifier("cueflux.settings.replaceAlert.confirm")
        alert.buttons[1].setAccessibilityIdentifier("cueflux.settings.replaceAlert.cancel")
        let cancel = alert.buttons[1]
        alert.window.initialFirstResponder = cancel
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return }
            self?.model.setOriginalsMode(.replace)
            self?.applyModel()
        }
        alert.window.makeFirstResponder(cancel)
    }

    private static let scanHelp = "Includes .mkv files in folders inside the chosen folder. Hidden folders, packages and folders named Originals are always skipped."
    private static let cancelHelp = "Off: stop at once and delete the unfinished copy. On: finish the current file, then stop. Files that haven't started stay as they are either way."
    private static let folderCaption = "Each original moves to an “Originals” folder next to it, and the optimized file takes its name and place. Plex shows Originals folders unless you exclude them in Plex."
    private static let trashCaption = "Originals go to the Trash. Drives with no Trash (many network and external drives) use an Originals folder instead."
    private static let replaceCaption = "The optimized file overwrites the original."
    private static let replaceNote = "**No backup is kept.** The original can't be recovered once it's replaced. CueFlux checks that the Cues are at the front before it replaces a file; if the check fails, the original stays as it is."
    private static let replaceTitle = "Replace originals without a backup?"
    private static let replaceMessage = "With Replace in place, each optimized file overwrites its original and no backup is kept, so replaced originals can't be recovered. CueFlux checks that the Cues are at the front before it replaces a file, and leaves the original alone if the check fails."
}

private enum PrefPalette {
    static var secondary: NSColor { NSColor(named: NSColor.Name("secondaryText")) ?? .secondaryLabelColor }
    static var warning: NSColor { NSColor(named: NSColor.Name("warningOrange")) ?? .systemOrange }
    static var failure: NSColor { NSColor(named: NSColor.Name("failureRed")) ?? .systemRed }
}
