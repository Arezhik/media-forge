import AppKit
import MP4ToMKVCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: MainWindowController?

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        installMenus()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let controller = MainWindowController()
        controller.showWindow(nil)
        self.controller = controller
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    @objc func chooseSourceFolder(_ sender: Any?) {
        controller?.chooseSourceFolder(sender)
    }

    @objc func chooseBackupFolder(_ sender: Any?) {
        controller?.chooseBackupFolder(sender)
    }

    @objc func startConversion(_ sender: Any?) {
        controller?.startConversion(sender)
    }

    private func installMenus() {
        let main = NSMenu()
        let appMenu = NSMenu()
        appMenu.addItem(item("Quit MP4 to MKV", action: #selector(NSApplication.terminate(_:)), key: "q"))
        let appItem = NSMenuItem()
        appItem.submenu = appMenu
        appMenu.items.first?.target = NSApp
        main.addItem(appItem)

        let fileMenu = NSMenu(title: "File")
        fileMenu.addItem(item("Choose Source Folder…", action: #selector(chooseSourceFolder(_:)), key: "o"))
        fileMenu.addItem(item("Choose Backup Folder…", action: #selector(chooseBackupFolder(_:)), key: "b"))
        fileMenu.addItem(.separator())
        fileMenu.addItem(item("Start", action: #selector(startConversion(_:)), key: "r"))
        let fileItem = NSMenuItem()
        fileItem.submenu = fileMenu
        main.addItem(fileItem)

        NSApp.mainMenu = main
        NSApp.windowsMenu = nil
    }

    private func item(_ title: String, action: Selector, key: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }
}
