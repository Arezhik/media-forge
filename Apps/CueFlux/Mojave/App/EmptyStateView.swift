import AppKit

/// Empty, folder-chosen, and nothing-to-optimize placeholders. They replace the table.
final class EmptyStateView: NSView {
    var onPrimary: (() -> Void)?
    var onShowAll: (() -> Void)?

    private let stack = NSStackView()
    private let glyph = NSImageView()
    private let titleField = NSTextField(labelWithString: "")
    private let detailField = NSTextField(wrappingLabelWithString: "")
    private let primary = NSButton(title: "Choose Folder…", target: nil, action: nil)
    private let showAll = NSButton(title: "Show All Files", target: nil, action: nil)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        glyph.imageScaling = .scaleProportionallyUpOrDown
        glyph.setAccessibilityElement(false)
        titleField.font = NSFont.systemFont(ofSize: 17, weight: .semibold)
        titleField.alignment = .center
        detailField.font = NSFont.systemFont(ofSize: 13)
        detailField.alignment = .center
        detailField.maximumNumberOfLines = 4
        detailField.textColor = NSColor(named: NSColor.Name("secondaryText")) ?? .labelColor
        detailField.preferredMaxLayoutWidth = 440
        primary.bezelStyle = .rounded
        primary.target = self
        primary.action = #selector(primaryClick(_:))
        showAll.bezelStyle = .rounded
        showAll.target = self
        showAll.action = #selector(showAllClick(_:))
        showAll.setAccessibilityIdentifier("cueflux.nothingOptimizable.showAll")
        stack.addArrangedSubview(glyph)
        stack.addArrangedSubview(titleField)
        stack.addArrangedSubview(detailField)
        stack.addArrangedSubview(primary)
        stack.addArrangedSubview(showAll)
        addSubview(stack)
        NSLayoutConstraint.activate([
            glyph.widthAnchor.constraint(equalToConstant: 56),
            glyph.heightAnchor.constraint(equalToConstant: 56),
            detailField.widthAnchor.constraint(lessThanOrEqualToConstant: 440),
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -20),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func apply(_ model: AppModel) {
        titleField.font = NSFont.systemFont(ofSize: 17, weight: .semibold)
        if model.showsNothingToOptimize {
            setAccessibilityIdentifier("cueflux.nothingOptimizable")
            setGlyph("cueflux-glyph-front", tint: .systemGreen)
            titleField.stringValue = "Nothing to Optimize"
            let hidden = model.nothingToOptimizeHiddenLine ?? ""
            detailField.stringValue = hidden
            detailField.isHidden = hidden.isEmpty
            primary.isHidden = true
            primary.keyEquivalent = ""
            showAll.isHidden = false
        } else if model.folder == nil {
            setAccessibilityIdentifier("cueflux.emptyState")
            setGlyph("cueflux-glyph-film", tint: .tertiaryLabelColor)
            titleField.stringValue = "Choose a Folder to Scan"
            detailField.stringValue = Self.chooseDetail
            detailField.isHidden = false
            primary.isHidden = false
            primary.title = "Choose Folder…"
            primary.keyEquivalent = "\r"
            showAll.isHidden = true
        } else {
            setAccessibilityIdentifier("cueflux.readyState")
            setGlyph("cueflux-glyph-scan", tint: .labelColor)
            titleField.stringValue = model.readyTitle
            detailField.stringValue = model.readyDetail
            detailField.isHidden = false
            primary.isHidden = false
            primary.title = model.folderAvailable ? "Scan" : "Choose Folder…"
            primary.keyEquivalent = "\r"
            showAll.isHidden = true
        }
    }

    private func setGlyph(_ name: String, tint: NSColor) {
        let image = NSImage(named: name)
        image?.isTemplate = true
        glyph.image = image
        glyph.contentTintColor = tint
    }

    func clearDefaultButton() {
        primary.keyEquivalent = ""
    }

    @objc private func primaryClick(_ sender: Any?) { onPrimary?() }

    @objc private func showAllClick(_ sender: Any?) { onShowAll?() }

    private static let chooseDetail = "CueFlux will check .mkv files in the folder you choose. Hidden folders, packages, and folders named Originals are skipped."
}
