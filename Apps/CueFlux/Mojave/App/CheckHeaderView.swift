import AppKit

/// Header checkbox over the check column. Clicks select or clear every optimizable row.
final class CheckHeaderView: NSTableHeaderView {
    let checkbox: NSButton = {
        let button = NSButton(checkboxWithTitle: "", target: nil, action: nil)
        button.title = ""
        button.allowsMixedState = true
        button.setAccessibilityIdentifier("cueflux.table.headerCheckbox")
        button.setAccessibilityLabel("Include all optimizable files")
        return button
    }()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        addSubview(checkbox)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        placeCheckbox()
    }

    func apply(model: AppModel?) {
        switch model?.headerCheckState {
        case .checked:
            checkbox.state = .on
        case .mixed:
            checkbox.state = .mixed
        case .unchecked, .none:
            checkbox.state = .off
        }
        let busy = model?.isBusy ?? true
        checkbox.isEnabled = !busy && (model?.optimizableCount ?? 0) > 0
        placeCheckbox()
    }

    private func placeCheckbox() {
        guard tableView != nil else { return }
        let rect = headerRect(ofColumn: 0)
        let size = checkbox.fittingSize
        checkbox.frame = NSRect(
            x: rect.minX + 12,
            y: rect.midY - size.height / 2,
            width: size.width,
            height: size.height
        )
    }
}
