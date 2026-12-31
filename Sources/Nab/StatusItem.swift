import AppKit

final class StatusItem: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let captureItem = NSMenuItem(title: "Capture", action: #selector(capture), keyEquivalent: "")
    private let shortcutNote = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let onCapture: () -> Void
    private let onScreenshots: () -> Void
    private let onSettings: () -> Void
    private let claimShortcut: () -> Bool
    private var restoreIcon: Task<Void, Never>?

    /// `claimShortcut` returns whether the shortcut is ours. It is asked each time the menu opens.
    init(
        onCapture: @escaping () -> Void, onScreenshots: @escaping () -> Void, onSettings: @escaping () -> Void,
        claimShortcut: @escaping () -> Bool
    ) {
        self.onCapture = onCapture
        self.onScreenshots = onScreenshots
        self.onSettings = onSettings
        self.claimShortcut = claimShortcut
        super.init()

        let screenshots = NSMenuItem(title: "Screenshots…", action: #selector(openScreenshots), keyEquivalent: "")
        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        let quit = NSMenuItem(title: "Quit Nab", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        for item in [captureItem, screenshots, settings] { item.target = self }

        let menu = NSMenu()
        menu.delegate = self
        menu.items = [captureItem, shortcutNote, .separator(), screenshots, settings, .separator(), quit]
        item.menu = menu
        item.button?.image = Brand.menuBarIcon
    }

    func confirmCopy() {
        restoreIcon?.cancel()
        item.button?.image = Brand.menuBarCopied
        restoreIcon = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            item.button?.image = Brand.menuBarIcon
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let shortcut = Shortcut.current
        captureItem.keyEquivalent = shortcut.menuKey
        captureItem.keyEquivalentModifierMask = shortcut.modifiers
        shortcutNote.title = "\(shortcut.label) is used by another app"
        shortcutNote.isHidden = claimShortcut()
    }

    @objc private func capture() { onCapture() }
    @objc private func openScreenshots() { onScreenshots() }
    @objc private func openSettings() { onSettings() }
}
