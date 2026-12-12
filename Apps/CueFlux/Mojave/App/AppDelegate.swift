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
            mirror: { AppLog.write($0) }
        )
        model = AppModel()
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
        menu.addItem(item(HelpMenuCatalog.licensesTitle, action: #selector(showLicenses(_:)), key: "", id: HelpMenuCatalog.licensesID))
        NSApp.helpMenu = menu
        return menu
    }

    @objc private func exportDebugLog(_ sender: Any?) { model.exportDebugLog() }

    @objc private func showLicenses(_ sender: Any?) { model.showLicenses() }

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
