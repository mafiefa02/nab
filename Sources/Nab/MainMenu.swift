import AppKit

/// Seen only while Nab has a window. It also gives those windows their usual ⌘ keys.
enum MainMenu {
    /// The windows handle Undo and Copy themselves. Nothing in them can be redone, so there is no Redo.
    static func install(settings: Selector, guide: Selector, updates: NSMenuItem?) {
        let nab = menu("Nab", [
            NSMenuItem(title: "Settings…", action: settings, keyEquivalent: ","),
            NSMenuItem(title: "Getting Started…", action: guide, keyEquivalent: ""),
            updates,
            .separator(),
            NSMenuItem(title: "Hide Nab", action: #selector(AppDelegate.hideNab), keyEquivalent: "h"),
            hideOthers(),
            NSMenuItem(title: "Show All", action: #selector(NSApplication.unhideAllApplications), keyEquivalent: ""),
            .separator(),
            NSMenuItem(title: "Quit Nab", action: #selector(NSApplication.terminate), keyEquivalent: "q"),
        ].compactMap(\.self))
        let edit = menu("Edit", [
            NSMenuItem(title: "Undo", action: Selector(("undo:")), keyEquivalent: "z"),
            .separator(),
            NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"),
            NSMenuItem(title: "Select All", action: #selector(NSText.selectAll), keyEquivalent: "a"),
        ])
        let window = menu("Window", [
            NSMenuItem(title: "Minimize", action: #selector(NSWindow.performMiniaturize), keyEquivalent: "m"),
            NSMenuItem(title: "Close", action: #selector(NSWindow.performClose), keyEquivalent: "w"),
        ])
        let bar = NSMenu()
        for menu in [nab, edit, window] {
            let item = NSMenuItem()
            item.submenu = menu
            bar.addItem(item)
        }
        NSApp.mainMenu = bar
        NSApp.windowsMenu = window
    }

    private static func menu(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
        let menu = NSMenu(title: title)
        menu.items = items
        return menu
    }

    private static func hideOthers() -> NSMenuItem {
        let item = NSMenuItem(title: "Hide Others", action: #selector(NSApplication.hideOtherApplications), keyEquivalent: "h")
        item.keyEquivalentModifierMask = [.command, .option]
        return item
    }
}
