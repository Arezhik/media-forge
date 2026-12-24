import AppKit
import CueFluxMojaveCore

/// The one CueFlux window: toolbar, path, banner, results, and footer.
final class MainWindowController: NSWindowController, NSWindowDelegate {
    let model: AppModel
    private let toolbar: ToolbarController
    private let table = ResultsTableController()
    private let pathStrip = PathStripView()
    private let banner = BannerView()
    private let middle = NSView()
    private let empty = EmptyStateView()
    private let scroll = NSScrollView()
    private let footer = FooterBar()
    private let optimizeSheet: OptimizeSheetController

    init(model: AppModel) {
        self.model = model
        toolbar = ToolbarController(model: model)
        optimizeSheet = OptimizeSheetController(model: model)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = model.windowTitle
        window.minSize = NSSize(width: 680, height: 420)
        window.identifier = NSUserInterfaceItemIdentifier("cueflux.mainWindow")
        super.init(window: window)
        window.delegate = self
        model.attachMainWindow(window)
        build()
        toolbar.install(on: window)
        banner.onDismiss = { [weak model] in
            guard let model else { return }
            if model.outcome != nil {
                model.dismissOutcome()
            } else if model.banner != nil {
                model.dismissBanner()
            } else {
                model.dismissNoTrashNote()
            }
        }
        banner.onReveal = { [weak model] in model?.showOptimizedInFinder() }
        empty.onPrimary = { [weak model] in
            guard let model else { return }
            if model.folder == nil || !model.folderAvailable {
                model.chooseFolder()
            } else {
                model.scan()
            }
        }
        empty.onShowAll = { [weak model] in model?.setOptimizableOnly(false) }
        model.onChange = { [weak self] in
            let immediate = self?.model.takeImmediateRefresh() ?? false
            DispatchQueue.main.async {
                self?.noteModelChange(immediate: immediate)
            }
        }
        refresh()
        window.center()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        model.mainWindowShouldClose()
    }

    func windowWillClose(_ notification: Notification) {
        model.mainWindowWillClose()
    }

    private func build() {
        guard let content = window?.contentView else { return }
        table.model = model
        table.install(in: scroll)
        let column = NSStackView()
        column.orientation = .vertical
        column.alignment = .width
        column.spacing = 0
        column.detachesHiddenViews = true
        column.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(column)
        middle.translatesAutoresizingMaskIntoConstraints = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        empty.translatesAutoresizingMaskIntoConstraints = false
        middle.addSubview(scroll)
        middle.addSubview(empty)
        column.addArrangedSubview(pathStrip)
        column.addArrangedSubview(banner)
        column.addArrangedSubview(middle)
        column.addArrangedSubview(footer)
        pathStrip.setContentHuggingPriority(.required, for: .vertical)
        banner.setContentHuggingPriority(.required, for: .vertical)
        footer.setContentHuggingPriority(.required, for: .vertical)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            column.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            column.topAnchor.constraint(equalTo: content.topAnchor),
            column.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: middle.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: middle.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: middle.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: middle.bottomAnchor),
            empty.leadingAnchor.constraint(equalTo: middle.leadingAnchor),
            empty.trailingAnchor.constraint(equalTo: middle.trailingAnchor),
            empty.topAnchor.constraint(equalTo: middle.topAnchor),
            empty.bottomAnchor.constraint(equalTo: middle.bottomAnchor),
            middle.heightAnchor.constraint(greaterThanOrEqualToConstant: 120),
        ])
    }

    private var refreshCoalescer = RefreshCoalescer()
    private var scheduledRefresh: DispatchWorkItem?

    /// Ordinary model ticks share one refresh per interval. Terminal events and
    /// user actions pass `immediate` and draw now.
    private func noteModelChange(immediate: Bool) {
        switch refreshCoalescer.noteChange(immediate: immediate) {
        case .refreshNow:
            scheduledRefresh?.cancel()
            scheduledRefresh = nil
            refresh()
        case .alreadyScheduled:
            break
        case .schedule(let delay):
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.scheduledRefresh = nil
                if self.refreshCoalescer.performScheduled() {
                    self.refresh()
                }
            }
            scheduledRefresh = work
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
    }

    private func refresh() {
        window?.title = model.windowTitle
        pathStrip.apply(model)
        banner.apply(model)
        defer {
            footer.apply(model)
            toolbar.refresh()
            syncOptimizeSheet()
        }
        let paint = model.currentTablePaint()
        let placeholder = model.showsNothingToOptimize || (model.rows.isEmpty && !model.isScanning)
        scroll.isHidden = placeholder
        empty.isHidden = !placeholder
        if placeholder {
            empty.apply(model)
        } else {
            empty.clearDefaultButton()
            switch paint {
            case .full:
                table.reload()
            case let .rows(keys, recountHeader):
                table.reloadActivityRows(pathKeys: keys, recountHeader: recountHeader)
            }
        }
    }

    /// One sheet at a time. A quit alert already attached blocks the optimize sheet.
    private func syncOptimizeSheet() {
        guard let window else { return }
        if model.showsOptimizeSheet {
            if window.attachedSheet == nil {
                optimizeSheet.reload()
                window.beginSheet(optimizeSheet.window!, completionHandler: nil)
                optimizeSheet.focusIfNeeded()
            } else if window.attachedSheet === optimizeSheet.window {
                optimizeSheet.reload()
            }
        } else if let sheet = window.attachedSheet, sheet === optimizeSheet.window {
            window.endSheet(sheet)
        }
    }
}
