import AppKit
import Sparkle
import Testing
@testable import Nab

@Suite(.serialized) @MainActor struct UpdaterTests {
    /// Stands in for Sparkle, and for what the user does in Nab.
    @MainActor final class World {
        var isInUse = false
        var installs = 0
        var changes = 0
        let sparkle = SPUStandardUpdaterController(
            startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil
        ).updater

        func updater(version: String = "1.0.1") throws -> Updater {
            try #require(Updater(
                info: ["SUFeedURL": "https://example.com/appcast.xml", "CFBundleShortVersionString": version],
                isInUse: { self.isInUse }, onChange: { self.changes += 1 }
            ))
        }

        func download(to updater: Updater) -> Bool {
            updater.updater(sparkle, willInstallUpdateOnQuit: .empty()) { self.installs += 1 }
        }
    }

    let world = World()

    @Test func aBuildWithoutAFeedHasNoUpdater() {
        #expect(Updater(info: ["CFBundleShortVersionString": "1.0"], isInUse: { false }, onChange: {}) == nil)
    }

    @Test(arguments: [(false, false), (false, true), (true, false), (true, true)])
    func aRestartIsRefusedOnlyWhenItWouldDisturb(isCapturing: Bool, hasWindow: Bool) throws {
        for cause in [Updater.Cause.away, .asked] {
            world.isInUse = false
            world.installs = 0
            let updater = try world.updater()
            #expect(world.download(to: updater))
            updater.restart(cause)
            #expect(world.installs == 1)

            world.isInUse = isCapturing || hasWindow
            let isRefused = isCapturing || (cause == .away && hasWindow)
            #expect(Updater.mayQuit(isCapturing: isCapturing, updater: updater) == !isRefused)
            guard isRefused else { continue }

            // It is ready again, so an open window no longer holds off a quit by the user.
            #expect(Updater.mayQuit(isCapturing: false, updater: updater))
            world.isInUse = false
            updater.restart(cause)
            #expect(world.installs == 2)
            #expect(Updater.mayQuit(isCapturing: false, updater: updater))
        }
    }

    @Test func aQuitByTheUserIsRefusedOnlyDuringACapture() throws {
        let updater = try world.updater()
        world.isInUse = true
        for updater in [nil, updater] {
            #expect(Updater.mayQuit(isCapturing: false, updater: updater))
            #expect(!Updater.mayQuit(isCapturing: true, updater: updater))
        }

        _ = world.download(to: updater)
        let changes = world.changes
        #expect(Updater.mayQuit(isCapturing: false, updater: updater))
        #expect(!Updater.mayQuit(isCapturing: true, updater: updater))
        #expect(updater.update != nil && world.changes == changes)
    }

    @Test func theMenuItemFollowsTheUpdate() throws {
        let updater = try world.updater()
        let item = updater.menuItem()
        _ = updater.validateMenuItem(item)
        #expect(item.title == "Check for Updates…")

        _ = world.download(to: updater)
        #expect(updater.validateMenuItem(item) && item.title == "Restart to Update")
        _ = NSApplication.shared.sendAction(try #require(item.action), to: item.target, from: item)
        #expect(world.installs == 1)

        updater.updater(world.sparkle, didFinishUpdateCycleFor: .updatesInBackground, error: CocoaError(.fileNoSuchFile))
        _ = updater.validateMenuItem(item)
        #expect(item.title == "Check for Updates…")
    }

    @Test func theChoiceInSettingsIsKeptAndExplained() throws {
        try restoringDefaults {
            let updater = try world.updater(version: "1.0.1-nightly.20261231.57")
            let settings = settings(updater)
            let popUp = try #require(updatesPopUp(in: settings.window.contentView))
            let current = "You have Nab 1.0.1-nightly.20261231.57."
            let choices: [(String, Updater.Track, Set<String>, String)] = [
                ("Nightly", .nightly, ["nightly"], "Nightly versions come from the newest code and can have bugs."),
                ("Off", .off, ["nightly"], "To look for a new one, choose Check for Updates… in the Nab menu."),
                ("Stable", .stable, [], "The next stable version replaces it."),
            ]
            for (title, track, channels, note) in choices {
                popUp.selectItem(withTitle: title)
                popUp.sendAction(popUp.action, to: popUp.target)
                #expect(try world.updater().track == track)
                #expect(updater.allowedChannels(for: world.sparkle) == channels)
                #expect(popUp.titleOfSelectedItem == title)
                #expect(popUp.accessibilityHelp() == "\(current) \(note)")
            }

            _ = world.download(to: updater)
            settings.showUpdates()
            let ready = "is ready. It installs while you are away, or when you quit Nab."
            #expect(popUp.accessibilityHelp()?.hasSuffix(ready) == true)
        }
    }

    @Test func aStableVersionHasAShortNote() throws {
        try restoringDefaults {
            let updater = try world.updater()
            updater.track = .stable
            #expect(updatesPopUp(in: settings(updater).window.contentView)?.accessibilityHelp() == "You have Nab 1.0.1.")
        }
    }

    @Test func withoutAnUpdaterSettingsHasNoRowForIt() {
        #expect(updatesPopUp(in: settings(nil).window.contentView) == nil)
    }

    private func restoringDefaults(_ body: () throws -> Void) rethrows {
        let keys = ["nightly", "SUEnableAutomaticChecks", "SUAutomaticallyUpdate"]
        let before = keys.map { UserDefaults.standard.object(forKey: $0) }
        defer { for (key, value) in zip(keys, before) { UserDefaults.standard.set(value, forKey: key) } }
        try body()
    }

    private func settings(_ updater: Updater?) -> SettingsWindow {
        SettingsWindow(
            shelf: Shelf(folder: FileManager.default.temporaryDirectory.appending(path: "nab-settings-\(UUID().uuidString)"), keep: .month),
            updater: updater, changeShortcut: { _ in nil }, pauseShortcut: { _ in }, isShortcutTaken: { false },
            onKeepChange: {}, onMenuBarChange: {}, onClose: {}
        )
    }

    private func updatesPopUp(in view: NSView?) -> NSPopUpButton? {
        if let popUp = view as? NSPopUpButton, popUp.accessibilityLabel() == "Updates" { return popUp }
        return view?.subviews.lazy.compactMap { updatesPopUp(in: $0) }.first
    }
}
