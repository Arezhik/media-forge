import AppKit
import CueFluxMojaveCore

/// Four textured toolbar buttons: Choose Folder, Scan/Stop, Filter Optimizable, Optimize Now.
final class ToolbarController: NSObject, NSToolbarDelegate {
    private let model: AppModel
    private let choose = NSButton()
    private let scan = NSButton()
    private let filter = NSButton()
    private let optimize = NSButton()
    private let chooseID = NSToolbarItem.Identifier("cueflux.toolbar.chooseFolder")
    private let scanID = NSToolbarItem.Identifier("cueflux.toolbar.scan")
    private let filterID = NSToolbarItem.Identifier("cueflux.toolbar.optimizable")
    private let optimizeID = NSToolbarItem.Identifier("cueflux.toolbar.optimize")
    private lazy var scanWidth: CGFloat = fittedScanWidth()
    private weak var toolbar: NSToolbar?
    private var loggedToolbarState = false
    private var pinnedSizeConstraints: [ObjectIdentifier: [NSLayoutConstraint]] = [:]

    init(model: AppModel) {
        self.model = model
        super.init()
        configure(choose, title: "Choose Folder…", glyph: "cueflux-glyph-folder", id: "cueflux.toolbar.chooseFolder", action: #selector(chooseFolder(_:)), toggle: false)
        configure(scan, title: "Scan", glyph: "cueflux-glyph-scan", id: "cueflux.toolbar.scan", action: #selector(scanOrStop(_:)), toggle: false)
        configure(filter, title: "Filter Optimizable", glyph: nil, id: "cueflux.toolbar.optimizable", action: #selector(toggleFilter(_:)), toggle: true)
        configure(optimize, title: "Optimize Now", glyph: nil, id: "cueflux.toolbar.optimize", action: #selector(optimizeNow(_:)), toggle: false)
    }

    func install(on window: NSWindow) {
        let toolbar = NSToolbar(identifier: "CueFluxMain")
        toolbar.delegate = self
        toolbar.allowsUserCustomization = false
        toolbar.autosavesConfiguration = false
        toolbar.displayMode = .iconOnly
        window.toolbar = toolbar
        toolbar.isVisible = true
        self.toolbar = toolbar
    }

    func refresh() {
        let flags = model.commands.flags
        choose.isEnabled = flags.canChooseFolder
        if model.isScanning {
            scan.title = "Stop"
            setGlyph(scan, "cueflux-glyph-stop")
            scan.isEnabled = true
        } else {
            scan.title = "Scan"
            setGlyph(scan, "cueflux-glyph-scan")
            scan.isEnabled = flags.canScan
        }
        filter.isEnabled = flags.canFilter
        filter.state = flags.optimizableOnly ? .on : .off
        filter.toolTip = model.optimizableToggleHelp
        filter.setAccessibilityValue(flags.optimizableOnly ? "on" : "off")
        if model.isOptimizing {
            optimize.title = model.isStopping ? "Stopping…" : "Stop"
            setGlyph(optimize, "cueflux-glyph-stop")
            optimize.isEnabled = !model.isStopping
        } else {
            optimize.title = "Optimize Now"
            optimize.image = nil
            optimize.imagePosition = .noImage
            optimize.isEnabled = flags.canOptimize
            optimize.toolTip = flags.canOptimize ? nil : "Check at least one file to optimize."
        }
        optimize.setAccessibilityValue("\(flags.checkedCount) checked")
        logToolbarStateIfNeeded()
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        itemOrder
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        itemOrder
    }

    func toolbar(
        _ toolbar: NSToolbar,
        itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        switch itemIdentifier {
        case chooseID: return pinned(choose, id: chooseID, width: choose.fittingSize.width)
        case scanID: return pinned(scan, id: scanID, width: scanWidth)
        case filterID: return pinned(filter, id: filterID, width: 126)
        case optimizeID: return pinned(optimize, id: optimizeID, width: 112)
        default: return nil
        }
    }

    private var itemOrder: [NSToolbarItem.Identifier] {
        [chooseID, scanID, .flexibleSpace, filterID, .space, optimizeID]
    }

    private func pinned(_ button: NSButton, id: NSToolbarItem.Identifier, width: CGFloat) -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: id)
        item.view = button
        item.label = ""
        let width = max(width, 60)
        let height = max(button.fittingSize.height, 24)
        button.translatesAutoresizingMaskIntoConstraints = false
        let key = ObjectIdentifier(button)
        if let previous = pinnedSizeConstraints[key] {
            NSLayoutConstraint.deactivate(previous)
            button.removeConstraints(previous)
        }
        let constraints = [
            button.widthAnchor.constraint(equalToConstant: width),
            button.heightAnchor.constraint(equalToConstant: height),
        ]
        NSLayoutConstraint.activate(constraints)
        pinnedSizeConstraints[key] = constraints
        button.frame = NSRect(x: 0, y: 0, width: width, height: height)
        item.minSize = NSSize(width: width, height: height)
        item.maxSize = NSSize(width: width, height: height)
        return item
    }

    /// Logs once, the first time refresh runs after the toolbar is installed.
    /// install(on:) runs before the window is on screen, so frames are not meaningful there.
    private func logToolbarStateIfNeeded() {
        guard loggedToolbarState == false, let tb = toolbar else { return }
        loggedToolbarState = true
        let frames = tb.items.compactMap { item -> String? in
            guard item.view != nil else { return nil }
            return NSStringFromRect(item.view?.frame ?? .zero)
        }.joined(separator: ",")
        DebugLog.shared.record(.lifecycle, "Toolbar visible=\(tb.isVisible) items=\(tb.items.count) frames=\(frames)")
    }

    private func fittedScanWidth() -> CGFloat {
        let scanWidth = scan.fittingSize.width
        scan.title = "Stop"
        let stopWidth = scan.fittingSize.width
        scan.title = "Scan"
        return max(scanWidth, stopWidth, 84)
    }

    private func configure(
        _ button: NSButton,
        title: String,
        glyph: String?,
        id: String,
        action: Selector,
        toggle: Bool
    ) {
        button.title = title
        button.bezelStyle = .texturedRounded
        button.setButtonType(toggle ? .pushOnPushOff : .momentaryPushIn)
        button.bezelStyle = .texturedRounded
        button.target = self
        button.action = action
        button.setAccessibilityIdentifier(id)
        if let glyph { setGlyph(button, glyph) }
    }

    private func setGlyph(_ button: NSButton, _ name: String) {
        let image = NSImage(named: name)
        image?.isTemplate = true
        image?.size = NSSize(width: 14, height: 14)
        button.image = image
        button.imagePosition = .imageLeading
    }

    @objc private func chooseFolder(_ sender: Any?) {
        model.chooseFolder()
    }

    @objc private func scanOrStop(_ sender: Any?) {
        if model.isScanning { model.stopScan() } else { model.scan() }
    }

    @objc private func toggleFilter(_ sender: NSButton) {
        model.setOptimizableOnly(sender.state == .on)
    }

    @objc private func optimizeNow(_ sender: Any?) {
        if model.isOptimizing {
            model.stopOptimizing()
        } else {
            model.showsOptimizeSheet = true
        }
    }
}
