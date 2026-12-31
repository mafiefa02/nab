import AppKit
import Carbon.HIToolbox

/// Shows the capture shortcut. Pressing it records new keys.
final class ShortcutField: NSButton {
    struct Note: Equatable {
        let text: String
        var isWarning = true
    }

    /// What to say about the shortcut, each time that changes.
    var onNote: (Note?) -> Void = { _ in }

    private let change: (Shortcut) -> String?
    private let pause: (Bool) -> Void
    private let isTaken: () -> Bool
    /// Set only while recording.
    private var listener: Any?

    var isRecording: Bool { listener != nil }

    init(change: @escaping (Shortcut) -> String?, pause: @escaping (Bool) -> Void, isTaken: @escaping () -> Bool) {
        self.change = change
        self.pause = pause
        self.isTaken = isTaken
        super.init(frame: .zero)
        bezelStyle = .automatic
        target = self
        action = #selector(pressed)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }

    /// Asks again whether another app has the keys.
    func refresh() {
        guard !isRecording else { return }
        show(problem: nil)
    }

    func record() {
        guard !isRecording else { return }
        // A monitor sees ⌘W and ⌘Q before the menu does.
        listener = NSEvent.addLocalMonitorForEvents(
            matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] event in
            guard let self else { return event }
            return self.handle(event)
        }
        guard isRecording else { return }
        pause(true)
        window?.makeFirstResponder(self)
        name("Press the new keys", color: .secondaryLabelColor)
        say(Note(text: "Escape keeps \(Shortcut.current.label).", isWarning: false))
    }

    func cancel() {
        stop(problem: nil)
    }

    func press(_ keys: Shortcut) {
        guard isRecording else { return }
        if keys == .current || (keys.keyCode == kVK_Escape && keys.modifiers.isEmpty) {
            cancel()
        } else if !keys.isComfortable {
            say(Note(text: "Hold two modifier keys, one of them ⌘ or ⌃, as in ⇧⌘X. F1 to F20 work alone."))
        } else if keys.isUsedByMacOS {
            say(Note(text: "macOS uses \(keys.label). Choose different keys."))
        } else {
            stop(problem: change(keys))
        }
    }

    private func handle(_ event: NSEvent) -> NSEvent? {
        guard event.type == .keyDown else {
            let isInside = event.window == window && bounds.contains(convert(event.locationInWindow, from: nil))
            if !isInside { cancel() }
            return event
        }
        // The key that started the recording may still be held.
        if !event.isARepeat {
            press(Shortcut(keyCode: Int(event.keyCode), modifiers: event.modifierFlags))
        }
        return nil
    }

    private func stop(problem: String?) {
        guard let listener else { return }
        NSEvent.removeMonitor(listener)
        self.listener = nil
        pause(false)
        show(problem: problem)
    }

    private func show(problem: String?) {
        let keys = Shortcut.current.label
        name(keys, color: .labelColor)
        if let problem {
            say(Note(text: problem))
        } else if isTaken() {
            onNote(Note(text: "Another app uses \(keys). Choose different keys."))
        } else {
            onNote(nil)
        }
    }

    private func name(_ text: String, color: NSColor) {
        attributedTitle = NSAttributedString(string: text, attributes: [
            .foregroundColor: color, .font: NSFont.systemFont(ofSize: NSFont.systemFontSize),
        ])
        setAccessibilityLabel("Capture shortcut, \(text)")
    }

    /// Also spoken, because VoiceOver does not notice text that changes next to the focus.
    private func say(_ note: Note) {
        onNote(note)
        NSAccessibility.post(element: window ?? self, notification: .announcementRequested, userInfo: [
            .announcement: note.text, .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }

    @objc private func pressed() {
        if isRecording { cancel() } else { record() }
    }
}
