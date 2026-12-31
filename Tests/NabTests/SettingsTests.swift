import AppKit
import Carbon.HIToolbox
import Testing
@testable import Nab

@MainActor struct SettingsTests {
    /// Every way that recording can end.
    enum Ending: CaseIterable {
        case escape, sameKeys, newKeys, refusedKeys, cancelledTwice, pressedAgain
    }

    @Test(arguments: Ending.allCases)
    func theShortcutIsClaimedAgainOnce(after ending: Ending) {
        var pauses: [Bool] = []
        var asked: [Shortcut] = []
        let field = ShortcutField(
            change: { asked.append($0); return ending == .refusedKeys ? "No." : nil },
            pause: { pauses.append($0) }, isTaken: { false }
        )
        var note: ShortcutField.Note?
        field.onNote = { note = $0 }
        let other = Shortcut(keyCode: kVK_F19, modifiers: [.control, .option, .shift, .command])

        field.performClick(nil)
        #expect(pauses == [true])
        field.press(Shortcut(keyCode: kVK_ANSI_W, modifiers: .command))
        #expect(field.isRecording && note?.isWarning == true && asked.isEmpty)

        switch ending {
        case .escape: field.press(Shortcut(keyCode: kVK_Escape, modifiers: []))
        case .sameKeys: field.press(.current)
        case .newKeys, .refusedKeys: field.press(other)
        case .cancelledTwice: field.cancel(); field.cancel()
        case .pressedAgain: field.performClick(nil)
        }
        #expect(!field.isRecording)
        #expect(pauses == [true, false])
        #expect(asked == (ending == .newKeys || ending == .refusedKeys ? [other] : []))
        #expect(note?.text == (ending == .refusedKeys ? "No." : nil))
    }

    @Test func theLastOfSeveralQuickChoicesWins() async throws {
        let before = UserDefaults.standard.string(forKey: "keep")
        defer { UserDefaults.standard.set(before, forKey: "keep") }
        Keep.chosen = .month
        let folder = FileManager.default.temporaryDirectory.appending(path: "nab-settings-\(UUID().uuidString)")
        let shelf = Shelf(folder: folder, keep: .month)
        let (changes, changed) = AsyncStream.makeStream(of: Keep.self)
        let settings = SettingsWindow(
            shelf: shelf, updater: nil, changeShortcut: { _ in nil }, pauseShortcut: { _ in }, isShortcutTaken: { false },
            onKeepChange: { changed.yield(.chosen) }, onMenuBarChange: {}, onClose: {}
        )
        let popUp = try #require(find(NSPopUpButton.self, in: settings.window.contentView))

        for choice in ["1 day", "Don't keep", "1 week"] {
            popUp.selectItem(withTitle: choice)
            popUp.sendAction(popUp.action, to: popUp.target)
        }
        for await keep in changes where keep == .week { break }
        #expect(Keep.chosen == .week)
        #expect(await shelf.keep == .week)
    }

    @Test func hidingTheMenuBarIconSaysHowToGetBack() throws {
        let before = UserDefaults.standard.object(forKey: "menuBar")
        defer { UserDefaults.standard.set(before, forKey: "menuBar") }
        UserDefaults.standard.removeObject(forKey: "menuBar")
        var changes: [Bool] = []
        let settings = SettingsWindow(
            shelf: Shelf(folder: FileManager.default.temporaryDirectory.appending(path: "nab-settings-\(UUID().uuidString)"), keep: .month),
            updater: nil, changeShortcut: { _ in nil }, pauseShortcut: { _ in }, isShortcutTaken: { false },
            onKeepChange: {}, onMenuBarChange: { changes.append(StatusItem.isWanted) }, onClose: {}
        )
        let menuBar = try #require(find(NSSwitch.self, in: settings.window.contentView))
        #expect(menuBar.state == .on && menuBar.accessibilityHelp() == nil)

        menuBar.performClick(nil)
        #expect(changes == [false])
        #expect(menuBar.accessibilityHelp() != nil)

        menuBar.performClick(nil)
        #expect(changes == [false, true])
        #expect(menuBar.accessibilityHelp() == nil)
    }

    private func find<T: NSView>(_ type: T.Type, in view: NSView?) -> T? {
        view as? T ?? view?.subviews.lazy.compactMap { find(type, in: $0) }.first
    }
}
