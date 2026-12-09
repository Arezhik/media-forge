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
    private let pathField = NSTextField(string: "")
    private let chooseButton = NSButton(title: "Choose\u{2026}", target: nil, action: nil)
    private let statusField = NSTextField(wrappingLabelWithString: "")
    private let statusRow = NSStackView()
    private var keyObserver: NSObjectProtocol?
    private var volumeObservers: [NSObjectProtocol] = []
    /// Width pins created before their views share an ancestor. Activated at the end of build().
    private var deferredConstraints: [NSLayoutConstraint] = []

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
        observeFolderAvailability()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let keyObserver {
            NotificationCenter.default.removeObserver(keyObserver)
        }
        let workspace = NSWorkspace.shared.notificationCenter
        for token in volumeObservers {
            workspace.removeObserver(token)
        }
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
        // Column is an ancestor of the picker rows only after the block is in the window.
        activateDeferredConstraints()
        // #127 paints the sheet link. Resolving the named color here keeps the asset linked.
        _ = PrefPalette.linkText
    }

    private func addRow(_ title: String, control: NSView) -> Void {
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
        addChoice(column, mode: .chosenFolder, caption: Self.anotherFolderCaption, extra: chosenFolderBlock(pinnedTo: column))
        addChoice(column, mode: .trash, caption: Self.trashCaption, extra: trashWarning())
        addChoice(column, mode: .replace, caption: Self.replaceCaption, extra: replaceWarning())
        return column
    }

    private func addChoice(_ column: NSStackView, mode: OriginalsMode, caption: String, extra: NSView? = nil) {
        let radio = NSButton(radioButtonWithTitle: mode.summaryText, target: self, action: #selector(originalsChanged(_:)))
        radio.setAccessibilityIdentifier("cueflux.settings.originals.\(mode.rawValue)")
        if mode == .chosenFolder {
            radio.setAccessibilityHelp(caption)
        }
        radios[mode] = radio
        column.addArrangedSubview(radio)
        let captionRow = indented(helpField(caption))
        column.addArrangedSubview(captionRow)
        if let extra {
            column.addArrangedSubview(indented(extra))
            if mode == .chosenFolder {
                column.setCustomSpacing(7, after: captionRow)
            }
        }
    }

    /// Picker row and note stay in the hierarchy. Width pins survive a hidden-then-shown stack.
    private func chosenFolderBlock(pinnedTo column: NSStackView) -> NSView {
        let block = NSStackView()
        block.orientation = .vertical
        block.alignment = .leading
        block.spacing = 6

        pathField.isEditable = false
        pathField.isSelectable = true
        pathField.isBezeled = true
        pathField.bezelStyle = .squareBezel
        pathField.drawsBackground = true
        pathField.backgroundColor = .textBackgroundColor
        pathField.font = NSFont.systemFont(ofSize: 11)
        pathField.usesSingleLineMode = true
        pathField.maximumNumberOfLines = 1
        pathField.lineBreakMode = .byTruncatingMiddle
        pathField.cell?.lineBreakMode = .byTruncatingMiddle
        pathField.cell?.usesSingleLineMode = true
        pathField.cell?.truncatesLastVisibleLine = true
        pathField.cell?.wraps = false
        pathField.cell?.isScrollable = false
        pathField.setAccessibilityIdentifier("cueflux.settings.originals.chosenFolder.path")
        pathField.setAccessibilityLabel("Originals folder")
        pathField.translatesAutoresizingMaskIntoConstraints = false
        pathField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        pathField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        pathField.heightAnchor.constraint(equalToConstant: 20).isActive = true

        chooseButton.bezelStyle = .rounded
        chooseButton.controlSize = .small
        chooseButton.font = NSFont.systemFont(ofSize: 11)
        chooseButton.target = self
        chooseButton.action = #selector(chooseAnotherFolder(_:))
        chooseButton.setAccessibilityIdentifier("cueflux.settings.originals.chosenFolder.choose")
        chooseButton.translatesAutoresizingMaskIntoConstraints = false
        chooseButton.setContentHuggingPriority(.required, for: .horizontal)
        chooseButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        chooseButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 64).isActive = true

        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 6
        row.translatesAutoresizingMaskIntoConstraints = false
        row.addArrangedSubview(glyph("cueflux-glyph-folder", tint: PrefPalette.secondary, side: 13))
        row.addArrangedSubview(pathField)
        row.addArrangedSubview(chooseButton)

        statusField.font = NSFont.systemFont(ofSize: 11)
        statusField.textColor = .labelColor
        statusField.preferredMaxLayoutWidth = 330
        statusField.setAccessibilityIdentifier("cueflux.settings.originals.chosenFolder.status")
        statusField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        statusRow.orientation = .horizontal
        statusRow.alignment = .firstBaseline
        statusRow.spacing = 6
        statusRow.translatesAutoresizingMaskIntoConstraints = false
        statusRow.addArrangedSubview(glyph("cueflux-glyph-warning", tint: PrefPalette.warning, side: 12))
        statusRow.addArrangedSubview(statusField)
        statusRow.isHidden = true

        block.addArrangedSubview(row)
        block.addArrangedSubview(statusRow)
        // Do not activate yet: addChoice evaluates this block before it is inside column.
        deferredConstraints.append(row.widthAnchor.constraint(equalTo: column.widthAnchor, constant: -20))
        deferredConstraints.append(statusRow.widthAnchor.constraint(equalTo: column.widthAnchor, constant: -20))
        return block
    }

    /// Activates stored pins once both items are in one window or share a superview ancestor.
    private func activateDeferredConstraints() {
        var pending: [NSLayoutConstraint] = []
        var ready: [NSLayoutConstraint] = []
        for constraint in deferredConstraints {
            if constraintSharesInstalledAncestor(constraint) {
                ready.append(constraint)
            } else {
                pending.append(constraint)
            }
        }
        deferredConstraints = pending
        if !ready.isEmpty {
            NSLayoutConstraint.activate(ready)
        }
    }

    private func constraintSharesInstalledAncestor(_ constraint: NSLayoutConstraint) -> Bool {
        guard let first = constraint.firstItem as? NSView,
              let second = constraint.secondItem as? NSView else {
            return false
        }
        if let firstWindow = first.window, firstWindow === second.window {
            return true
        }
        var ancestors = Set<ObjectIdentifier>()
        var cursor: NSView? = first
        while let view = cursor {
            ancestors.insert(ObjectIdentifier(view))
            cursor = view.superview
        }
        cursor = second
        while let view = cursor {
            if ancestors.contains(ObjectIdentifier(view)) {
                return true
            }
            cursor = view.superview
        }
        return false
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

    private func glyph(_ name: String, tint: NSColor, side: CGFloat = 16) -> NSImageView {
        let imageView = NSImageView()
        let image = NSImage(named: NSImage.Name(name))
        image?.isTemplate = true
        imageView.image = image
        imageView.contentTintColor = tint
        imageView.setAccessibilityElement(false)
        imageView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            imageView.widthAnchor.constraint(equalToConstant: side),
            imageView.heightAnchor.constraint(equalToConstant: side),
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
        applyChosenFolder()
        fit()
    }

    private func applyChosenFolder() {
        let selected = model.originalsMode == .chosenFolder
        if let path = model.chosenFolderPath, !path.isEmpty {
            pathField.stringValue = (path as NSString).abbreviatingWithTildeInPath
            pathField.textColor = .labelColor
            pathField.toolTip = path
            pathField.setAccessibilityValue(path)
            chooseButton.title = "Change\u{2026}"
            chooseButton.setAccessibilityLabel("Change originals folder")
        } else {
            pathField.stringValue = "No folder chosen"
            pathField.textColor = PrefPalette.secondary
            pathField.toolTip = nil
            pathField.setAccessibilityValue("No folder chosen")
            chooseButton.title = "Choose\u{2026}"
            chooseButton.setAccessibilityLabel("Choose originals folder")
        }
        chooseButton.isEnabled = selected
        let note = selected ? noteText(for: model.anotherFolderStatus) : nil
        if let note {
            statusField.stringValue = note
            statusRow.isHidden = false
        } else {
            statusRow.isHidden = true
        }
    }

    /// Exact picker notes. Nil means the note line stays hidden.
    private func noteText(for status: AnotherFolderStatus) -> String? {
        switch status {
        case .noFolder:
            return "No folder chosen. Choose one before optimizing."
        case let .unavailable(name):
            return "\u{201C}\(name)\u{201D} isn\u{2019}t available. Connect the drive or choose another folder."
        case .inside:
            return "This folder is inside \u{201C}\(scannedFolderName())\u{201D}, the scanned folder. Choose a folder outside it."
        case .isScanned:
            return "This folder is the scanned folder. Choose a different folder."
        case .parentOfScanned:
            return "Originals would go into \u{201C}\(scannedFolderName())\u{201D} itself. Choose a different folder."
        case let .notWritable(name):
            return "\u{201C}\(name)\u{201D} can\u{2019}t be written to. Choose another folder."
        case .ready:
            return nil
        }
    }

    private func scannedFolderName() -> String {
        guard let path = model.folder?.path else { return "" }
        return Self.finderName(atPath: path)
    }

    private static func finderName(atPath path: String) -> String {
        let name = FileManager.default.displayName(atPath: path)
        if !name.isEmpty { return name }
        let component = URL(fileURLWithPath: path).lastPathComponent
        return component.isEmpty ? path : component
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
    /// Another folder only changes the mode. It never opens the picker.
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

    @objc private func chooseAnotherFolder(_ sender: NSButton) {
        let saved = model.chosenFolderPath.map { URL(fileURLWithPath: $0, isDirectory: true) }
        presentChooser(startingAt: startFolder(preferred: saved))
    }

    private func presentChooser(startingAt directory: URL) {
        FilePanels.chooseFolder(
            title: "Choose",
            message: "Choose where originals go. They keep the scanned folder\u{2019}s name and subfolders.",
            prompt: "Choose",
            directoryURL: directory,
            attachedTo: window
        ) { [weak self] url in
            DispatchQueue.main.async {
                self?.resolveChosenFolder(url)
            }
        }
    }

    private func resolveChosenFolder(_ url: URL?) {
        guard let url else { return }
        if let refusal = model.chooseOriginalsFolder(url) {
            presentRefusalAlert(refusal, chosen: url)
            return
        }
        applyModel()
        NSAccessibility.post(element: pathField, notification: .valueChanged)
    }

    /// Saved folder if it exists, else the nearest existing ancestor, else /Volumes.
    private func startFolder(preferred: URL?) -> URL {
        let volumes = URL(fileURLWithPath: "/Volumes", isDirectory: true)
        guard let preferred else { return volumes }
        var candidate = preferred.standardizedFileURL
        if Self.directoryExists(candidate.path) { return candidate }
        while candidate.path != "/" {
            candidate.deleteLastPathComponent()
            if Self.directoryExists(candidate.path) { return candidate }
        }
        return volumes
    }

    private static func directoryExists(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    private func presentRefusalAlert(_ refusal: AnotherFolderRefusal, chosen: URL) {
        guard let window, window.attachedSheet == nil else { return }
        let copy = Self.refusalCopy(
            for: refusal,
            chosenName: Self.finderName(atPath: chosen.path),
            scannedName: scannedFolderName()
        )
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = copy.message
        alert.informativeText = copy.text
        alert.addButton(withTitle: "Choose Another Folder\u{2026}")
        alert.addButton(withTitle: "Cancel")
        alert.buttons[1].keyEquivalent = "\u{1b}"
        alert.window.identifier = NSUserInterfaceItemIdentifier("cueflux.settings.folderAlert")
        alert.window.contentView?.setAccessibilityIdentifier("cueflux.settings.folderAlert")
        alert.buttons[0].setAccessibilityIdentifier("cueflux.settings.folderAlert.choose")
        alert.buttons[1].setAccessibilityIdentifier("cueflux.settings.folderAlert.cancel")
        let parent = chosen.deletingLastPathComponent()
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return }
            DispatchQueue.main.async {
                guard let self else { return }
                self.presentChooser(startingAt: self.startFolder(preferred: parent))
            }
        }
    }

    private static func refusalCopy(
        for refusal: AnotherFolderRefusal,
        chosenName: String,
        scannedName: String
    ) -> (message: String, text: String) {
        switch refusal {
        case .inside:
            return (
                "Originals can\u{2019}t go inside the scanned folder",
                "\u{201C}\(chosenName)\u{201D} is inside \u{201C}\(scannedName)\u{201D}, the folder CueFlux is scanning, so originals there could be scanned again. Choose a folder outside \u{201C}\(scannedName)\u{201D}, such as one on another drive."
            )
        case .isScanned:
            return (
                "Originals can\u{2019}t go inside the scanned folder",
                "\u{201C}\(scannedName)\u{201D} is the folder CueFlux is scanning, so originals there could be scanned again. Choose a folder outside \u{201C}\(scannedName)\u{201D}, such as one on another drive."
            )
        case .parentOfScanned:
            return (
                "Originals would land in the scanned folder",
                "Originals keep the scanned folder\u{2019}s name, so choosing \u{201C}\(chosenName)\u{201D} would put them in \u{201C}\(scannedName)\u{201D} itself, next to the optimized files. Choose a different folder."
            )
        }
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

    /// Window key and volume changes recompute the picker note. The model chain covers the rest.
    private func observeFolderAvailability() {
        guard keyObserver == nil, let window else { return }
        keyObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            self?.applyModel()
        }
        let workspace = NSWorkspace.shared.notificationCenter
        let names = [
            NSWorkspace.didMountNotification,
            NSWorkspace.didUnmountNotification,
            NSWorkspace.didRenameVolumeNotification,
        ]
        for name in names {
            let token = workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.applyModel()
            }
            volumeObservers.append(token)
        }
    }

    private static let scanHelp = "Includes .mkv files in folders inside the chosen folder. Hidden folders, packages and folders named Originals are always skipped."
    private static let cancelHelp = "Off: stop at once and delete the unfinished copy. On: finish the current file, then stop. Files that haven't started stay as they are either way."
    private static let folderCaption = "Each original moves to an “Originals” folder next to it, and the optimized file takes its name and place. Plex shows Originals folders unless you exclude them in Plex."
    private static let anotherFolderCaption = "Originals move to the folder below, inside a folder named for the scanned folder, with their subfolders kept. The optimized file takes the original\u{2019}s name and place."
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
    /// Sheet link color for #127. Preferences does not paint with it.
    static var linkText: NSColor { NSColor(named: NSColor.Name("linkText")) ?? .controlAccentColor }
}
