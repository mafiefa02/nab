import AppKit

/// Never seen, because Nab has no menu bar of its own. It gives Nab's windows their usual ⌘ keys.
enum MainMenu {
    static func make(settings: Selector) -> NSMenu {
        let menu = NSMenu()
        for items in [
            [("Settings…", settings, ","), ("Hide Nab", #selector(AppDelegate.hideNab), "h"), ("Quit Nab", #selector(NSApplication.terminate), "q")],
            [("Undo", Selector(("undo:")), "z"), ("Copy", #selector(NSText.copy(_:)), "c"), ("Select All", #selector(NSText.selectAll), "a")],
            [("Close", #selector(NSWindow.performClose), "w"), ("Minimize", #selector(NSWindow.performMiniaturize), "m")],
        ] {
            let item = NSMenuItem()
            item.submenu = NSMenu()
            item.submenu?.items = items.map { NSMenuItem(title: $0.0, action: $0.1, keyEquivalent: $0.2) }
            menu.addItem(item)
        }
        return menu
    }
}
