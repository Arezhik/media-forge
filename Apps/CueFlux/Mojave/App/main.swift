import AppKit

let application = NSApplication.shared
let appDelegate = AppDelegate()
application.delegate = appDelegate
application.setActivationPolicy(.regular)
MainMenu.install()
application.run()

enum MainMenu {
    static func install() {
        let main = NSMenu()
        let appMenu = NSMenu(title: "CueFlux")
        appMenu.addItem(withTitle: "About CueFlux", action: nil, keyEquivalent: "")
        let preferences = NSMenuItem(title: "Preferences…", action: nil, keyEquivalent: ",")
        preferences.isEnabled = false
        appMenu.addItem(preferences)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit CueFlux", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        let windowMenu = NSMenu(title: "Window")
        NSApp.windowsMenu = windowMenu
        for menu in [appMenu, editMenu, windowMenu] {
            let item = NSMenuItem()
            item.submenu = menu
            main.addItem(item)
        }
        NSApp.mainMenu = main
    }
}
