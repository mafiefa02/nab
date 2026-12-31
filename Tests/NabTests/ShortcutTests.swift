import AppKit
import Carbon.HIToolbox
import Testing
@testable import Nab

@MainActor struct ShortcutTests {
    @Test func theLabelListsModifiersInTheOrderMacOSUses() {
        #expect(Shortcut(keyCode: kVK_F5, modifiers: [.command, .shift, .option, .control]).label == "⌃⌥⇧⌘F5")
        #expect(Shortcut(keyCode: kVK_Space, modifiers: [.command, .control]).label == "⌃⌘Space")
    }

    @Test func eachKeyIsOnePiece() {
        #expect(Shortcut(keyCode: kVK_Space, modifiers: [.command, .shift]).keys == ["⇧", "⌘", "Space"])
    }

    @Test(arguments: [
        (kVK_ANSI_C, .command, false), // would break copying everywhere
        (kVK_ANSI_E, [.shift, .option], false), // types a character
        (kVK_ANSI_X, [], false),
        (kVK_ANSI_X, .shift, false),
        (kVK_ANSI_X, [.shift, .command], true),
        (kVK_Space, [.control, .option], true),
        (kVK_F6, [], true),
    ] as [(Int, NSEvent.ModifierFlags, Bool)])
    func onlyKeysThatOtherAppsCanSpareAreAllowed(keyCode: Int, modifiers: NSEvent.ModifierFlags, allowed: Bool) {
        #expect(Shortcut(keyCode: keyCode, modifiers: modifiers).isComfortable == allowed)
    }

    @Test func capsLockAndOtherFlagsDoNotCount() {
        #expect(Shortcut(keyCode: kVK_ANSI_X, modifiers: [.command, .shift, .capsLock, .function]) == .standard)
    }
}
