import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var hotKey: HotKey?
    private let shelf = Shelf(folder: Shelf.defaultFolder(), keep: .chosen)

    private lazy var controller: CaptureController = CaptureController(
        onCopied: { [weak self] in
            self?.keep($0)
            self?.guide.copied($0)
        },
        onEnded: { [weak self] in self?.guide.captureEnded() },
        onAccessNeeded: { [weak self] in self?.guide.accessNeeded() }
    )
    private lazy var guide: OnboardingGuide = OnboardingGuide(
        claimShortcut: { [weak self] in self?.claimShortcut() ?? false },
        warmUp: { [weak self] in self?.controller.warmUp() },
        onSettings: { [weak self] in self?.showSettings() },
        onClose: { [weak self] in self?.focus.giveBack() }
    )
    private lazy var statusItem: StatusItem = StatusItem(
        onCapture: { [weak self] in self?.controller.toggle() },
        onScreenshots: { [weak self] in self?.showScreenshots() },
        onSettings: { [weak self] in self?.showSettings() },
        onGuide: { [weak self] in self?.guide.open() },
        claimShortcut: { [weak self] in self?.claimShortcut() ?? false }
    )

    private let focus = FocusReturn()
    private var screenshots: ScreenshotsWindow?
    private var settings: SettingsWindow?
    private var unfinished: Task<Void, Never>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        _ = claimShortcut()
        _ = statusItem
        controller.warmUp()
        NSApp.mainMenu = MainMenu.make(settings: #selector(showSettings))
        clearOldPictures()
        guide.startIfNeeded()
    }

    /// Opening Nab again, from Spotlight or the Finder.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if guide.isUnfinished { guide.open() } else { showScreenshots() }
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Task {
            await screenshots?.deleteRemoved()
            await unfinished?.value
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    private func showScreenshots() {
        screenshots = screenshots ?? ScreenshotsWindow(
            shelf: shelf,
            onCopied: { [weak self] in self?.statusItem.confirmCopy() },
            onSettings: { [weak self] in self?.showSettings() },
            onClose: { [weak self] deleting in
                self?.focus.giveBack()
                self?.screenshots = nil
                self?.finishBeforeQuitting {
                    await deleting.value
                    self?.screenshots?.refresh() // it may be open again already
                }
            }
        )
        screenshots?.show()
    }

    /// AppKit turns its own Hide command off for an app without a Dock icon.
    @objc func hideNab() {
        focus.bringBack()
        NSApp.hide(nil)
    }

    @objc private func showSettings() {
        settings = settings ?? SettingsWindow(
            shelf: shelf,
            changeShortcut: { [weak self] in self?.change(to: $0) },
            pauseShortcut: { [weak self] isPaused in
                if isPaused { self?.hotKey = nil } else { _ = self?.claimShortcut() }
            },
            isShortcutTaken: { [weak self] in self?.claimShortcut() == false },
            onKeepChange: { [weak self] in self?.screenshots?.refresh() },
            onClose: { [weak self] in
                self?.focus.giveBack()
                self?.settings = nil
            }
        )
        settings?.show()
    }

    /// Nil when the new keys are ours, or why not.
    private func change(to shortcut: Shortcut) -> String? {
        hotKey = register(shortcut)
        guard hotKey != nil else { return "Another app uses \(shortcut.label). Choose different keys." }
        Shortcut.current = shortcut
        screenshots?.refresh()
        guide.shortcutChanged()
        return nil
    }

    private func register(_ shortcut: Shortcut) -> HotKey? {
        HotKey(keyCode: shortcut.keyCode, modifiers: shortcut.carbonModifiers) { [weak self] in
            self?.guide.shortcutPressed()
            self?.controller.toggle()
        }
    }

    private func claimShortcut() -> Bool {
        if hotKey == nil { hotKey = register(.current) }
        return hotKey != nil
    }

    private func keep(_ png: Data) {
        statusItem.confirmCopy()
        finishBeforeQuitting { [self] in
            _ = await shelf.save(png)
            screenshots?.refresh()
        }
    }

    private func finishBeforeQuitting(_ work: @escaping () async -> Void) {
        let earlier = unfinished
        unfinished = Task {
            await earlier?.value
            await work()
        }
    }

    /// Now and every hour, so pictures go on time even when nothing is captured.
    private func clearOldPictures() {
        Task {
            while true {
                _ = await shelf.shots()
                try? await Task.sleep(for: .seconds(3600), tolerance: .seconds(600))
            }
        }
    }
}
