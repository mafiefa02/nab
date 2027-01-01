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
        onOpenChange: { [weak self] in self?.windowsChanged() }
    )
    private lazy var updater: Updater? = Updater(
        info: Bundle.main.infoDictionary ?? [:],
        isInUse: { [weak self] in self?.isInUse ?? false },
        onChange: { [weak self] in self?.settings?.showUpdates() }
    )

    private let focus = FocusReturn()
    private var screenshots: ScreenshotsWindow? { didSet { windowsChanged() } }
    private var settings: SettingsWindow? { didSet { windowsChanged() } }
    /// Nil while the user has turned it off.
    private var statusItem: StatusItem?
    private var unfinished: Task<Void, Never>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        _ = claimShortcut()
        updateStatusItem()
        controller.warmUp()
        LightMask.warmUp()
        MainMenu.install(settings: #selector(showSettings), guide: #selector(openGuide), updates: updater?.menuItem())
        clearOldPictures()
        guide.startIfNeeded()
        updater?.start()
    }

    /// Opening Nab again, from Spotlight or the Finder, or a click on its Dock icon.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if hasWindow {
            sender.unhide(nil)
            sender.activate()
            for window in sender.windows where window.isMiniaturized { window.deminiaturize(nil) }
        } else if guide.isUnfinished {
            guide.open()
        } else {
            showScreenshots()
        }
        return false
    }

    /// Also true while it is minimized or hidden.
    private var hasWindow: Bool { guide.isOpen || screenshots != nil || settings != nil }

    /// Unfinished onboarding counts, because its window would open again after a restart.
    private var isInUse: Bool {
        controller.isCapturing || hasWindow || NSApp.modalWindow != nil || guide.isUnfinished
    }

    /// Nab has a Dock icon and its own menus only while it has a window.
    private func windowsChanged() {
        if hasWindow {
            NSApp.setActivationPolicy(.regular)
        } else {
            focus.giveBack()
            NSApp.setActivationPolicy(.accessory)
        }
    }

    private func updateStatusItem() {
        guard StatusItem.isWanted else { return statusItem = nil }
        statusItem = statusItem ?? StatusItem(
            onCapture: { [weak self] in self?.controller.toggle() },
            onScreenshots: { [weak self] in self?.showScreenshots() },
            onSettings: { [weak self] in self?.showSettings() },
            onGuide: { [weak self] in self?.guide.open() },
            claimShortcut: { [weak self] in self?.claimShortcut() ?? false },
            updates: updater?.menuItem()
        )
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // Asked first, because ⌘Z cannot bring back what deleteRemoved() deletes.
        guard mayQuit() else { return .terminateCancel }
        Task {
            await screenshots?.deleteRemoved()
            await unfinished?.value
            sender.reply(toApplicationShouldTerminate: mayQuit())
        }
        return .terminateLater
    }

    private func mayQuit() -> Bool {
        Updater.mayQuit(isCapturing: controller.isCapturing, updater: updater)
    }

    private func showScreenshots() {
        screenshots = screenshots ?? ScreenshotsWindow(
            shelf: shelf,
            onCopied: { [weak self] in self?.statusItem?.confirmCopy() },
            onSettings: { [weak self] in self?.showSettings() },
            onClose: { [weak self] deleting in
                self?.screenshots = nil
                self?.finishBeforeQuitting {
                    await deleting.value
                    self?.screenshots?.refresh() // it may be open again already
                }
            }
        )
        screenshots?.show()
    }

    /// The standard command can leave Nab in front, with nothing to see.
    @objc func hideNab() {
        focus.giveBack()
        NSApp.hide(nil)
    }

    @objc private func openGuide() { guide.open() }

    @objc private func showSettings() {
        settings = settings ?? SettingsWindow(
            shelf: shelf, updater: updater,
            changeShortcut: { [weak self] in self?.change(to: $0) },
            pauseShortcut: { [weak self] isPaused in
                if isPaused { self?.hotKey = nil } else { _ = self?.claimShortcut() }
            },
            isShortcutTaken: { [weak self] in self?.claimShortcut() == false },
            onKeepChange: { [weak self] in self?.screenshots?.refresh() },
            onMenuBarChange: { [weak self] in
                self?.updateStatusItem()
                self?.guide.menuBarChanged()
            },
            onClose: { [weak self] in self?.settings = nil }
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
        statusItem?.confirmCopy()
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
