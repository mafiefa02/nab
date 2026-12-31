import AppKit

final class StatusItem: NSObject, NSMenuDelegate {
    /// What the user chose in Settings.
    static var isWanted: Bool {
        get { UserDefaults.standard.object(forKey: "menuBar") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "menuBar") }
    }

    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let captureItem = NSMenuItem(title: "Capture", action: #selector(capture), keyEquivalent: "")
    private let shortcutNote = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let onCapture: () -> Void
    private let onScreenshots: () -> Void
    private let onSettings: () -> Void
    private let onGuide: () -> Void
    private let claimShortcut: () -> Bool
    private var restoreIcon: Task<Void, Never>?

    /// `claimShortcut` returns whether the shortcut is ours. It is asked each time the menu opens.
    /// `updates` is nil in a build that cannot update itself.
    init(
        onCapture: @escaping () -> Void, onScreenshots: @escaping () -> Void, onSettings: @escaping () -> Void,
        onGuide: @escaping () -> Void, claimShortcut: @escaping () -> Bool, updates: NSMenuItem?
    ) {
        self.onCapture = onCapture
        self.onScreenshots = onScreenshots
        self.onSettings = onSettings
        self.onGuide = onGuide
        self.claimShortcut = claimShortcut
        super.init()

        let screenshots = NSMenuItem(title: "Screenshots…", action: #selector(openScreenshots), keyEquivalent: "")
        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        let guide = NSMenuItem(title: "Getting Started…", action: #selector(openGuide), keyEquivalent: "")
        let quit = NSMenuItem(title: "Quit Nab", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        for item in [captureItem, screenshots, settings, guide] { item.target = self }

        let menu = NSMenu()
        menu.delegate = self
        menu.items = [captureItem, shortcutNote, .separator(), screenshots, settings, .separator(), guide]
            + [updates, quit].compactMap(\.self)
        item.menu = menu
        item.button?.image = Brand.menuBarIcon
    }

    isolated deinit { NSStatusBar.system.removeStatusItem(item) }

    func confirmCopy() {
        restoreIcon?.cancel()
        item.button?.image = Brand.menuBarCopied
        restoreIcon = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.item.button?.image = Brand.menuBarIcon
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let shortcut = Shortcut.current
        captureItem.keyEquivalent = shortcut.menuKey
        captureItem.keyEquivalentModifierMask = shortcut.modifiers
        shortcutNote.title = "Another app uses \(shortcut.label)"
        shortcutNote.isHidden = claimShortcut()
    }

    @objc private func capture() { onCapture() }
    @objc private func openScreenshots() { onScreenshots() }
    @objc private func openSettings() { onSettings() }
    @objc private func openGuide() { onGuide() }
}
