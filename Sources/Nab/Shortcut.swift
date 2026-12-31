import AppKit
import Carbon.HIToolbox

/// The keys that start a capture. Any code that shows or registers them reads `Shortcut.current`.
struct Shortcut: Equatable {
    let keyCode: Int
    let modifiers: NSEvent.ModifierFlags

    static let standard = Shortcut(keyCode: kVK_ANSI_X, modifiers: [.command, .shift])

    static var current: Shortcut {
        get {
            guard let saved = UserDefaults.standard.array(forKey: "shortcut") as? [Int], saved.count == 2 else { return standard }
            let shortcut = Shortcut(keyCode: saved[0], modifiers: .init(rawValue: UInt(bitPattern: saved[1])))
            return shortcut.isComfortable ? shortcut : standard
        }
        set { UserDefaults.standard.set([newValue.keyCode, Int(bitPattern: newValue.modifiers.rawValue)], forKey: "shortcut") }
    }

    init(keyCode: Int, modifiers: NSEvent.ModifierFlags) {
        self.keyCode = keyCode
        self.modifiers = modifiers.intersection([.control, .option, .shift, .command])
    }

    /// Such as "⇧⌘X".
    var label: String { keys.joined() }

    /// Such as "⇧", "⌘" and "X".
    var keys: [String] { modifierLabel.map(String.init) + [keyLabel] }

    /// What an NSMenuItem needs to show the same keys.
    var menuKey: String {
        if let special = Self.special[keyCode] { return special.menu }
        if let number = Self.functionKeys.firstIndex(of: keyCode) {
            return String(UnicodeScalar(NSF1FunctionKey + number).map(Character.init) ?? " ")
        }
        return Self.character(for: keyCode).lowercased()
    }

    var carbonModifiers: Int {
        let all: [(NSEvent.ModifierFlags, Int)] = [(.control, controlKey), (.option, optionKey), (.shift, shiftKey), (.command, cmdKey)]
        return all.reduce(0) { modifiers.contains($1.0) ? $0 | $1.1 : $0 }
    }

    /// Whether it can be held everywhere without taking keys that other apps need, such as ⌘C or ⌥⇧E.
    var isComfortable: Bool {
        if Self.functionKeys.contains(keyCode) { return true }
        let count = [.control, .option, .shift, .command].count { modifiers.contains($0) }
        return count >= 2 && !modifiers.isDisjoint(with: [.command, .control]) && !keyLabel.isEmpty
    }

    /// Whether macOS itself uses these keys, such as ⇧⌘4. It takes them first and reports no clash.
    var isUsedByMacOS: Bool {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr, let keys = list?.takeRetainedValue() as? [[String: Any]] else { return false }
        // macOS lists fn with F11 and the arrows, although they are pressed without it.
        let hasHiddenFn = Self.functionKeys.contains(keyCode)
            || [kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow].contains(keyCode)
        let same = [carbonModifiers, hasHiddenFn ? carbonModifiers | Int(kEventKeyModifierFnMask) : carbonModifiers]
        return keys.contains {
            guard $0[kHISymbolicHotKeyEnabled] as? Bool == true, $0[kHISymbolicHotKeyCode] as? Int == keyCode,
                  let modifiers = $0[kHISymbolicHotKeyModifiers] as? Int else { return false }
            return same.contains(modifiers)
        }
    }

    // MARK: Names

    private var modifierLabel: String {
        let all: [(NSEvent.ModifierFlags, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        return all.filter { modifiers.contains($0.0) }.map(\.1).joined()
    }

    private var keyLabel: String {
        if let special = Self.special[keyCode] { return special.label }
        if let number = Self.functionKeys.firstIndex(of: keyCode) { return "F\(number + 1)" }
        return Self.character(for: keyCode).uppercased()
    }

    private static let functionKeys = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
    ]

    private static let special: [Int: (label: String, menu: String)] = [
        kVK_Space: ("Space", " "), kVK_Return: ("↩", "\r"), kVK_Tab: ("⇥", "\t"), kVK_Delete: ("⌫", "\u{8}"),
        kVK_LeftArrow: ("←", "\u{F702}"), kVK_RightArrow: ("→", "\u{F703}"),
        kVK_UpArrow: ("↑", "\u{F700}"), kVK_DownArrow: ("↓", "\u{F701}"),
    ]

    /// What the key types on the keyboard layout in use, without modifiers.
    private static func character(for keyCode: Int) -> String {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return "" }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        var dead: UInt32 = 0, length = 0, characters = [UniChar](repeating: 0, count: 4)
        let status = data.withUnsafeBytes { bytes in
            UCKeyTranslate(
                bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress, UInt16(keyCode), UInt16(kUCKeyActionDisplay),
                0, UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 4, &length, &characters
            )
        }
        guard status == noErr else { return "" }
        return String(utf16CodeUnits: characters, count: length).trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters))
    }
}
