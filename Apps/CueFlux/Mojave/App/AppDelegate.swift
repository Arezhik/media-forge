import AppKit
import CueFluxMojaveCore
import os

/// Mirrors each debug log line to Console.app through os_log.
enum AppLog {
    private static let subsystem = "com.arezhik.CueFlux.Mojave"

    static func write(_ line: DebugLogLine) {
        let log = OSLog(subsystem: subsystem, category: line.category.rawValue)
        let type: OSLogType = line.isError ? .error : .info
        os_log("%{public}@", log: log, type: type, line.message)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var model: AppModel!
    private var controller: MainWindowController?
    private var preferences: PreferencesWindowController?

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        DebugLog.shared.configure(
            appName: "CueFlux",
            directory: DebugLog.libraryLogsDirectory(appName: "CueFlux"),
            homeDirectory: DiagnosticsPaths.realHome(),
            mirror: { AppLog.write($0) }
        )
        RunDiagnostics.shared.start()
        model = AppModel()
        RunDiagnostics.shared.activity = { [weak self] in self?.model?.diagnosticsActivity ?? "idle" }
        installMenus()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let controller = MainWindowController(model: model)
        controller.showWindow(nil)
        self.controller = controller
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        model.shouldTerminate()
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.willTerminate()
        RunDiagnostics.shared.stop()
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        let flags = model.commands.flags
        switch menuItem.action {
        case #selector(chooseFolder(_:)):
            return flags.canChooseFolder
        case #selector(scan(_:)):
            return flags.canScan
        case #selector(stop(_:)):
            return flags.isScanning || flags.isOptimizing
        case #selector(copyPaths(_:)):
            if NSApp.keyWindow?.firstResponder is NSTextView { return true }
            return flags.canCopyPath
        case #selector(selectAllOptimizable(_:)):
            return flags.canSelectAllOptimizable
        case #selector(deselectAll(_:)):
            return flags.canDeselectAll
        case #selector(exportCSV(_:)):
            return flags.canExportCSV
        case #selector(toggleOptimizableOnly(_:)):
            menuItem.state = flags.optimizableOnly ? .on : .off
            return flags.canFilter
        default:
            return true
        }
    }

    @objc func openPreferences(_ sender: Any?) {
        if preferences == nil {
            preferences = PreferencesWindowController(model: model)
        }
        preferences?.showWindow(sender)
    }

    @objc private func chooseFolder(_ sender: Any?) { model.chooseFolder() }

    @objc private func scan(_ sender: Any?) { model.scan() }

    @objc private func stop(_ sender: Any?) { model.stopCurrent() }

    @objc private func copyPaths(_ sender: Any?) {
        if let text = NSApp.keyWindow?.firstResponder as? NSTextView {
            text.copy(sender)
            return
        }
        model.copySelectedPaths()
    }

    @objc private func selectAllOptimizable(_ sender: Any?) { model.selectAllOptimizable() }

    @objc private func deselectAll(_ sender: Any?) { model.deselectAll() }

    @objc private func toggleOptimizableOnly(_ sender: Any?) {
        model.setOptimizableOnly(!model.optimizableOnly)
    }

    private func installMenus() {
        let main = NSMenu()
        add(appMenu(), to: main)
        add(fileMenu(), to: main)
        add(editMenu(), to: main)
        add(viewMenu(), to: main)
        add(windowMenu(), to: main)
        add(helpMenu(), to: main)
        NSApp.mainMenu = main
    }

    private func helpMenu() -> NSMenu {
        let menu = NSMenu(title: HelpMenuCatalog.menuTitle)
        menu.addItem(item(HelpMenuCatalog.exportDebugLogTitle, action: #selector(exportDebugLog(_:)), key: "", id: HelpMenuCatalog.exportDebugLogID))
        menu.addItem(.separator())
        menu.addItem(item(HelpMenuCatalog.licensesTitle, action: #selector(showLicenses(_:)), key: "", id: HelpMenuCatalog.licensesID))
        #if DEBUG
        menu.addItem(.separator())
        menu.addItem(item("Simulate Exception Crash", action: #selector(simulateExceptionCrash(_:)), key: "", id: "cueflux.menu.help.simulateExceptionCrash"))
        menu.addItem(item("Simulate Signal Crash", action: #selector(simulateSignalCrash(_:)), key: "", id: "cueflux.menu.help.simulateSignalCrash"))
        menu.addItem(.separator())
        menu.addItem(item("Simulate Hang", action: #selector(simulateHang(_:)), key: "", id: "cueflux.menu.help.simulateHang"))
        #endif
        NSApp.helpMenu = menu
        return menu
    }

    @objc private func exportDebugLog(_ sender: Any?) { model.exportDebugLog() }
    @objc private func exportCSV(_ sender: Any?) { model.exportCSV() }

    @objc private func showLicenses(_ sender: Any?) { model.showLicenses() }

    #if DEBUG
    /// Raised outside an event handler, so it reaches the uncaught-exception handler.
    @objc private func simulateExceptionCrash(_ sender: Any?) {
        DispatchQueue.main.async {
            NSException(name: .genericException, reason: "Simulated exception (Debug)", userInfo: nil).raise()
        }
    }

    @objc private func simulateSignalCrash(_ sender: Any?) {
        raise(SIGSEGV)
    }

    /// Blocks the main queue for 25 s: the log notes it at 5 s and the hang marker is written at 20 s.
    @objc private func simulateHang(_ sender: Any?) {
        Thread.sleep(forTimeInterval: 25)
    }
    #endif

    private func add(_ menu: NSMenu, to main: NSMenu) {
        let item = NSMenuItem()
        item.submenu = menu
        item.title = menu.title
        main.addItem(item)
    }

    private func appMenu() -> NSMenu {
        let menu = NSMenu(title: "CueFlux")
        let about = NSMenuItem(title: "About CueFlux", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        about.target = NSApp
        menu.addItem(about)
        menu.addItem(.separator())
        menu.addItem(item("Preferences…", action: #selector(openPreferences(_:)), key: ","))
        menu.addItem(.separator())
        let hide = NSMenuItem(title: "Hide CueFlux", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        hide.target = NSApp
        menu.addItem(hide)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit CueFlux", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        menu.addItem(quit)
        return menu
    }

    private func fileMenu() -> NSMenu {
        let menu = NSMenu(title: "File")
        menu.addItem(item("Choose Folder…", action: #selector(chooseFolder(_:)), key: "o"))
        menu.addItem(item("Scan", action: #selector(scan(_:)), key: "r"))
        menu.addItem(item("Stop", action: #selector(stop(_:)), key: "."))
        menu.addItem(.separator())
        let exportCSVItem = item("Export CSV…", action: #selector(exportCSV(_:)), key: "e", id: "cueflux.menu.exportCSV")
        exportCSVItem.keyEquivalentModifierMask = [.command, .shift]
        menu.addItem(exportCSVItem)
        return menu
    }

    private func editMenu() -> NSMenu {
        let menu = NSMenu(title: "Edit")
        menu.addItem(item("Copy", action: #selector(copyPaths(_:)), key: "c"))
        menu.addItem(item("Select All Optimizable", action: #selector(selectAllOptimizable(_:)), key: "", id: "cueflux.menu.selectAllOptimizable"))
        menu.addItem(item("Deselect All", action: #selector(deselectAll(_:)), key: "", id: "cueflux.menu.deselectAll"))
        return menu
    }

    private func viewMenu() -> NSMenu {
        let menu = NSMenu(title: "View")
        menu.addItem(item("Optimizable Only", action: #selector(toggleOptimizableOnly(_:)), key: "2"))
        return menu
    }

    private func windowMenu() -> NSMenu {
        let menu = NSMenu(title: "Window")
        menu.addItem(NSMenuItem(title: "Minimize", action: #selector(NSWindow.miniaturize(_:)), keyEquivalent: "m"))
        menu.addItem(NSMenuItem(title: "Zoom", action: #selector(NSWindow.zoom(_:)), keyEquivalent: ""))
        NSApp.windowsMenu = menu
        return menu
    }

    private func item(_ title: String, action: Selector, key: String, id: String? = nil) -> NSMenuItem {
        let menuItem = NSMenuItem(title: title, action: action, keyEquivalent: key)
        menuItem.target = self
        if let id { menuItem.identifier = NSUserInterfaceItemIdentifier(id) }
        return menuItem
    }
}
