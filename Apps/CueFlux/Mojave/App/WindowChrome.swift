import AppKit

/// Leading and trailing pins for a stack-arranged view. Hidden rows are detached, so the pins are
/// reapplied from `viewDidMoveToSuperview`. Never pin to the window content view.
final class EdgePin {
    static func install(on view: NSView, replacing previous: [NSLayoutConstraint]) -> [NSLayoutConstraint] {
        NSLayoutConstraint.deactivate(previous)
        guard let superview = view.superview else { return [] }
        let leading = view.leadingAnchor.constraint(equalTo: superview.leadingAnchor)
        let trailing = view.trailingAnchor.constraint(equalTo: superview.trailingAnchor)
        let priority = NSLayoutConstraint.Priority(rawValue: 999)
        leading.priority = priority
        trailing.priority = priority
        let installed = [leading, trailing]
        NSLayoutConstraint.activate(installed)
        return installed
    }
}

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
        edgeConstraints = EdgePin.install(on: self, replacing: edgeConstraints)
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
    private let percent = NSTextField(labelWithString: "")
    private let progress = NSProgressIndicator()
    private var progressWidth: NSLayoutConstraint!
    private var percentWidth: NSLayoutConstraint!
    private var barPercentGap: NSLayoutConstraint!
    private let percentSlot: CGFloat

    override init(frame frameRect: NSRect) {
        let percentFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        percentSlot = CGFloat(ceil(Double(("100%" as NSString).size(withAttributes: [.font: percentFont]).width)))
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: 30).isActive = true
        label.translatesAutoresizingMaskIntoConstraints = false
        label.font = NSFont.systemFont(ofSize: 12)
        label.textColor = NSColor(named: NSColor.Name("secondaryText")) ?? .labelColor
        label.lineBreakMode = .byTruncatingTail
        label.setAccessibilityIdentifier("cueflux.footer.summary")
        percent.translatesAutoresizingMaskIntoConstraints = false
        percent.font = percentFont
        percent.alignment = .right
        percent.textColor = NSColor(named: NSColor.Name("secondaryText")) ?? .labelColor
        percent.lineBreakMode = .byClipping
        percent.maximumNumberOfLines = 1
        percent.setAccessibilityIdentifier("cueflux.footer.percent")
        percent.setAccessibilityElement(false)
        progress.translatesAutoresizingMaskIntoConstraints = false
        progress.style = .bar
        progress.controlSize = .small
        progress.isIndeterminate = false
        progress.minValue = 0
        progress.maxValue = 1
        progress.setAccessibilityIdentifier("cueflux.footer.progress")
        addSubview(label)
        addSubview(progress)
        addSubview(percent)
        progressWidth = progress.widthAnchor.constraint(equalToConstant: 120)
        percentWidth = percent.widthAnchor.constraint(equalToConstant: 0)
        barPercentGap = progress.trailingAnchor.constraint(equalTo: percent.leadingAnchor, constant: -6)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.trailingAnchor.constraint(lessThanOrEqualTo: progress.leadingAnchor, constant: -8),
            progress.centerYAnchor.constraint(equalTo: centerYAnchor),
            progressWidth,
            barPercentGap,
            percent.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            percent.centerYAnchor.constraint(equalTo: centerYAnchor),
            percentWidth,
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
        if model.showsProgress, model.isOptimizing, let fraction = model.optimizeFraction {
            percent.isHidden = false
            percent.stringValue = "\(Int((fraction * 100).rounded()))%"
            percentWidth.constant = percentSlot
            barPercentGap.constant = -6
        } else {
            percent.stringValue = ""
            percentWidth.constant = 0
            percent.isHidden = !model.showsProgress
            barPercentGap.constant = 0
        }
    }
}
