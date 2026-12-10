import AppKit
import CueFluxMojaveCore

/// Warning, outcome, and no-trash banners. One is visible at a time.
final class BannerView: NSView {
    var onDismiss: (() -> Void)?
    var onReveal: (() -> Void)?

    private let box = NSBox()
    private let glyph = NSImageView()
    private let titleField = NSTextField(labelWithString: "")
    private let detailField = NSTextField(wrappingLabelWithString: "")
    private let dismissButton = NSButton(title: "Dismiss", target: nil, action: nil)
    private let revealButton = NSButton(title: "Show in Finder", target: nil, action: nil)
    private weak var model: AppModel?
    private var edgeConstraints: [NSLayoutConstraint] = []

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(.defaultLow, for: .horizontal)
        build()
    }

    /// Same full-width pin as the path strip. The banner is detached while hidden.
    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        edgeConstraints = EdgePin.install(on: self, replacing: edgeConstraints)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func apply(_ model: AppModel) {
        self.model = model
        if let outcome = model.outcome {
            let error = outcome.kind == .error
            show(
                title: outcome.title,
                detail: outcome.detail,
                glyphName: error ? "cueflux-glyph-failed" : "cueflux-glyph-success",
                tintName: error ? "failureRed" : nil,
                systemTint: error ? nil : .systemGreen,
                fillName: error ? "bannerErrorFill" : "bannerSuccessFill",
                identifier: error ? "cueflux.banner.error" : "cueflux.banner.success",
                reveal: !error,
                singleLine: outcome.singleLineDetail
            )
        } else if let text = model.banner {
            show(
                title: text,
                detail: "",
                glyphName: "cueflux-glyph-warning",
                tintName: "warningOrange",
                systemTint: nil,
                fillName: "bannerWarningFill",
                identifier: "cueflux.banner.warning",
                reveal: false,
                singleLine: false
            )
        } else if model.showsNoTrashNote {
            show(
                title: NoTrashNote.title(drives: [model.noTrashDriveName]),
                detail: NoTrashNote.detail,
                glyphName: "cueflux-glyph-drive",
                tintName: "infoAccent",
                systemTint: nil,
                fillName: "bannerInfoFill",
                identifier: "cueflux.banner.noTrash",
                reveal: false,
                singleLine: false
            )
        } else {
            isHidden = true
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        if let model { apply(model) }
    }

    private func build() {
        box.boxType = .custom
        box.cornerRadius = 6
        box.translatesAutoresizingMaskIntoConstraints = false
        glyph.translatesAutoresizingMaskIntoConstraints = false
        glyph.imageScaling = .scaleProportionallyUpOrDown
        glyph.setAccessibilityElement(false)
        titleField.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        titleField.maximumNumberOfLines = 2
        titleField.lineBreakMode = .byWordWrapping
        detailField.font = NSFont.systemFont(ofSize: 11)
        detailField.maximumNumberOfLines = 3
        detailField.textColor = NSColor(named: NSColor.Name("secondaryText")) ?? .labelColor
        dismissButton.bezelStyle = .rounded
        dismissButton.target = self
        dismissButton.action = #selector(dismiss(_:))
        dismissButton.setAccessibilityIdentifier("cueflux.banner.dismiss")
        revealButton.bezelStyle = .rounded
        revealButton.target = self
        revealButton.action = #selector(reveal(_:))
        revealButton.setAccessibilityIdentifier("cueflux.banner.showInFinder")
        let text = NSStackView(views: [titleField, detailField])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 2
        let row = NSStackView(views: [glyph, text, revealButton, dismissButton])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        text.setContentHuggingPriority(.defaultLow, for: .horizontal)
        text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        row.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(row)
        addSubview(box)
        NSLayoutConstraint.activate([
            glyph.widthAnchor.constraint(equalToConstant: 16),
            glyph.heightAnchor.constraint(equalToConstant: 16),
            box.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            box.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            box.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            box.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
            row.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 10),
            row.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -10),
            row.topAnchor.constraint(equalTo: box.topAnchor, constant: 8),
            row.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -8),
        ])
    }

    private func show(
        title: String,
        detail: String,
        glyphName: String,
        tintName: String?,
        systemTint: NSColor?,
        fillName: String,
        identifier: String,
        reveal: Bool,
        singleLine: Bool
    ) {
        isHidden = false
        setAccessibilityIdentifier(identifier)
        titleField.stringValue = title
        detailField.stringValue = detail
        detailField.maximumNumberOfLines = singleLine ? 1 : 3
        detailField.lineBreakMode = singleLine ? .byTruncatingMiddle : .byWordWrapping
        detailField.toolTip = singleLine ? detail : nil
        detailField.isHidden = detail.isEmpty
        let image = NSImage(named: glyphName)
        image?.isTemplate = true
        glyph.image = image
        let named = tintName.flatMap { NSColor(named: NSColor.Name($0)) }
        let tint = named ?? systemTint ?? .labelColor
        glyph.contentTintColor = tint
        box.fillColor = NSColor(named: NSColor.Name(fillName)) ?? .windowBackgroundColor
        box.borderColor = tint
        let strong = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        box.borderWidth = strong ? 2 : 1
        revealButton.isHidden = !reveal
        let dismissID = identifier == "cueflux.banner.noTrash" ? "cueflux.banner.noTrash.dismiss" : "cueflux.banner.dismiss"
        dismissButton.setAccessibilityIdentifier(dismissID)
        setAccessibilityLabel(detail.isEmpty ? title : "\(title). \(detail)")
    }

    @objc private func dismiss(_ sender: Any?) { onDismiss?() }

    @objc private func reveal(_ sender: Any?) { onReveal?() }
}
