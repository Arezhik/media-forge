import AppKit

/// 28 pt path under the toolbar. Hidden until a folder is chosen.
final class PathStripView: NSView {
    private let glyph = NSImageView()
    private let field = NSTextField(labelWithString: "")
    private let separator = NSBox()
    private var edgeConstraints: [NSLayoutConstraint] = []

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityIdentifier("cueflux.pathStrip")
        setAccessibilityLabel("Folder path")
        heightAnchor.constraint(equalToConstant: 28).isActive = true
        let image = NSImage(named: "cueflux-glyph-folder")
        image?.isTemplate = true
        glyph.image = image
        glyph.translatesAutoresizingMaskIntoConstraints = false
        glyph.imageScaling = .scaleProportionallyUpOrDown
        glyph.setAccessibilityElement(false)
        glyph.contentTintColor = NSColor(named: NSColor.Name("secondaryText"))
        field.translatesAutoresizingMaskIntoConstraints = false
        field.alignment = .left
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.font = NSFont.systemFont(ofSize: 12)
        field.textColor = NSColor(named: NSColor.Name("secondaryText")) ?? .labelColor
        field.lineBreakMode = .byTruncatingMiddle
        field.cell?.lineBreakMode = .byTruncatingMiddle
        field.setAccessibilityIdentifier("cueflux.pathStrip.path")
        field.isSelectable = true
        field.isEditable = false
        field.isBordered = false
        field.drawsBackground = false
        separator.boxType = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false
        addSubview(glyph)
        addSubview(field)
        addSubview(separator)
        NSLayoutConstraint.activate([
            glyph.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            glyph.centerYAnchor.constraint(equalTo: centerYAnchor),
            glyph.widthAnchor.constraint(equalToConstant: 12),
            glyph.heightAnchor.constraint(equalToConstant: 12),
            field.leadingAnchor.constraint(equalTo: glyph.trailingAnchor, constant: 6),
            field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            field.centerYAnchor.constraint(equalTo: centerYAnchor),
            separator.leadingAnchor.constraint(equalTo: leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: trailingAnchor),
            separator.bottomAnchor.constraint(equalTo: bottomAnchor),
            separator.heightAnchor.constraint(equalToConstant: 1),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Pin to the stack view, not the window. The strip is detached while hidden.
    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        NSLayoutConstraint.deactivate(edgeConstraints)
        edgeConstraints.removeAll()
        guard let sv = superview else { return }
        let leading = leadingAnchor.constraint(equalTo: sv.leadingAnchor)
        let trailing = trailingAnchor.constraint(equalTo: sv.trailingAnchor)
        let edgePriority = NSLayoutConstraint.Priority(rawValue: 999)
        leading.priority = edgePriority
        trailing.priority = edgePriority
        edgeConstraints = [leading, trailing]
        NSLayoutConstraint.activate(edgeConstraints)
    }

    func apply(_ model: AppModel) {
        let path = model.folderPathDisplay
        field.stringValue = path
        field.toolTip = path
        setAccessibilityValue(path)
        isHidden = model.folder == nil
    }
}

/// 30 pt summary plus the scan or optimize progress bar.
final class FooterBar: NSView {
    private let label = NSTextField(labelWithString: "")
    private let progress = NSProgressIndicator()
    private var progressWidth: NSLayoutConstraint!

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: 30).isActive = true
        label.translatesAutoresizingMaskIntoConstraints = false
        label.font = NSFont.systemFont(ofSize: 12)
        label.textColor = NSColor(named: NSColor.Name("secondaryText")) ?? .labelColor
        label.lineBreakMode = .byTruncatingTail
        label.setAccessibilityIdentifier("cueflux.footer.summary")
        progress.translatesAutoresizingMaskIntoConstraints = false
        progress.style = .bar
        progress.controlSize = .small
        progress.isIndeterminate = false
        progress.minValue = 0
        progress.maxValue = 1
        progress.setAccessibilityIdentifier("cueflux.footer.progress")
        addSubview(label)
        addSubview(progress)
        progressWidth = progress.widthAnchor.constraint(equalToConstant: 120)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            progress.leadingAnchor.constraint(greaterThanOrEqualTo: label.trailingAnchor, constant: 8),
            progress.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            progress.centerYAnchor.constraint(equalTo: centerYAnchor),
            progressWidth,
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func apply(_ model: AppModel) {
        label.stringValue = model.footerSummary
        progress.setAccessibilityLabel(model.progressLabel)
        progress.isHidden = !model.showsProgress
        progressWidth.constant = model.showsProgress ? 120 : 0
        if model.progressIndeterminate {
            progress.isIndeterminate = true
            progress.startAnimation(nil)
        } else {
            progress.isIndeterminate = false
            progress.stopAnimation(nil)
            progress.doubleValue = model.progressFraction ?? 0
        }
    }
}
