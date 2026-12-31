import AppKit
import Carbon.HIToolbox

final class SettingsWindow: NSObject, NSWindowDelegate {
    let window: NSWindow = FormWindow(
        contentRect: CGRect(x: 0, y: 0, width: 480, height: 200),
        styleMask: [.titled, .closable], backing: .buffered, defer: true
    )
    private let shelf: Shelf
    private let updater: Updater?
    private let onKeepChange: () -> Void
    private let onMenuBarChange: () -> Void
    private let onClose: () -> Void
    private var lastChoice: Task<Void, Never>?
    private var focus: NSKeyValueObservation?

    private let shortcut: ShortcutField
    private let keep = FormPopUp()
    private let menuBar = FormSwitch()
    private let login = FormSwitch()
    private let updates = FormPopUp()
    private let shortcutRow: FormRow
    private let keepRow: FormRow
    private let menuBarRow: FormRow
    private let loginRow: FormRow
    /// Nil in a build that cannot update itself.
    private let updatesRow: FormRow?
    private var rows: [FormRow] { [shortcutRow, keepRow, menuBarRow, loginRow, updatesRow].compactMap(\.self) }

    /// `changeShortcut` tries to claim new keys. It returns nil when it worked, or why not, ready to show.
    /// `pauseShortcut(true)` gives up the current keys while the user records new ones, `false` claims them again.
    init(
        shelf: Shelf, updater: Updater?,
        changeShortcut: @escaping (Shortcut) -> String?, pauseShortcut: @escaping (Bool) -> Void,
        isShortcutTaken: @escaping () -> Bool, onKeepChange: @escaping () -> Void,
        onMenuBarChange: @escaping () -> Void, onClose: @escaping () -> Void
    ) {
        self.shelf = shelf
        self.updater = updater
        self.onKeepChange = onKeepChange
        self.onMenuBarChange = onMenuBarChange
        self.onClose = onClose
        shortcut = ShortcutField(change: changeShortcut, pause: pauseShortcut, isTaken: isShortcutTaken)
        shortcutRow = FormRow("Capture shortcut", shortcut)
        keepRow = FormRow("Keep screenshots for", keep)
        menuBarRow = FormRow("Show in menu bar", menuBar)
        loginRow = FormRow("Launch at login", login)
        updatesRow = updater == nil ? nil : FormRow("Updates", updates)
        super.init()

        shortcut.onNote = { [weak self] note in
            self?.shortcutRow.show(note?.text, isWarning: note?.isWarning == true)
            self?.fitHeight()
        }
        for choice in [Keep.day, .week, .month, .nothing] {
            if choice == .nothing { keep.menu?.addItem(.separator()) }
            keep.addItem(withTitle: choice.label)
            keep.lastItem?.representedObject = choice
        }
        for track in [Updater.Track.stable, .nightly, .off] {
            if track == .off { updates.menu?.addItem(.separator()) }
            updates.addItem(withTitle: track.label)
            updates.lastItem?.representedObject = track
        }
        for (popUp, action, name) in [
            (keep, #selector(chooseKeep), "Keep screenshots for"), (updates, #selector(chooseUpdates), "Updates"),
        ] {
            popUp.isBordered = false
            popUp.target = self
            popUp.action = action
            popUp.setAccessibilityLabel(name)
        }
        showKeep()
        for (control, action, name) in [
            (menuBar, #selector(toggleMenuBar), "Show in menu bar"), (login, #selector(toggleLogin), "Launch at login"),
        ] {
            control.controlSize = .mini
            control.target = self
            control.action = action
            control.setAccessibilityLabel(name)
        }

        window.title = "Settings"
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.collectionBehavior = .moveToActiveSpace
        window.tabbingMode = .disallowed
        window.contentView = FormRow.group(rows)
        window.autorecalculatesKeyViewLoop = false
        window.initialFirstResponder = shortcut
        shortcut.nextKeyView = keep
        keep.nextKeyView = menuBar
        menuBar.nextKeyView = login
        login.nextKeyView = updater == nil ? shortcut : updates
        updates.nextKeyView = shortcut
        window.delegate = self
        focus = window.observe(\.firstResponder) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.showFocus() }
        }
        refresh()
        window.center()
    }

    /// Opens it, or brings it to the front.
    func show() {
        if !window.isVisible {
            refresh()
            window.makeFirstResponder(shortcut)
        }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        refresh()
        showFocus()
    }

    func windowDidResignKey(_ notification: Notification) {
        shortcut.cancel()
        showFocus()
    }

    func windowWillClose(_ notification: Notification) {
        shortcut.cancel()
        onClose()
    }

    private func refresh() {
        shortcut.refresh()
        showMenuBar()
        showLogin()
        showUpdates()
    }

    private func showFocus() {
        for row in rows {
            row.isFocused = window.isKeyWindow && window.firstResponder === row.control
        }
    }

    /// The top edge stays where it is.
    private func fitHeight() {
        guard let content = window.contentView else { return }
        var frame = window.frameRect(forContentRect: CGRect(origin: .zero, size: content.fittingSize))
        frame.origin = CGPoint(x: window.frame.minX, y: window.frame.maxY - frame.height)
        if frame != window.frame { window.setFrame(frame, display: true) }
    }

    // MARK: Keep

    private var chosenKeep: Keep? { keep.selectedItem?.representedObject as? Keep }

    private func showKeep() {
        keep.selectItem(at: keep.indexOfItem(withRepresentedObject: Keep.chosen))
        showKeepNote()
    }

    private func showKeepNote() {
        keepRow.show(Keep.chosen == .nothing ? nil : "Up to 500 MB. The oldest are deleted first.")
        fitHeight()
    }

    /// One at a time, so a quick second choice cannot reach the shelf before the first.
    @objc private func chooseKeep() {
        let earlier = lastChoice
        lastChoice = Task {
            await earlier?.value
            await applyKeep()
        }
    }

    private func applyKeep() async {
        guard let choice = chosenKeep, choice != .chosen else { return }
        let count = await shelf.count(losing: choice)
        // If it changed meanwhile, the next one in line handles it.
        guard choice == chosenKeep else { return }
        if count > 0 {
            guard await confirm(choice, losing: count) else { return showKeep() }
        }
        Keep.chosen = choice
        showKeepNote()
        await shelf.change(to: choice)
        onKeepChange()
    }

    private func confirm(_ choice: Keep, losing count: Int) async -> Bool {
        guard window.isVisible else { return false }
        let alert = NSAlert()
        let number = count.formatted()
        alert.messageText = count == 1 ? "Delete 1 screenshot?" : "Delete \(number) screenshots?"
        let reason = choice == .nothing
            ? "Nab will not keep new ones either."
            : "\(count == 1 ? "It is" : "They are") more than \(choice.label) old."
        alert.informativeText = "\(reason) This can't be undone. Press ⌘⌫ to delete."
        let delete = alert.addButton(withTitle: count == 1 ? "Delete 1 Screenshot" : "Delete \(number) Screenshots")
        delete.hasDestructiveAction = true
        delete.keyEquivalent = "\u{7f}" // what ⌫ sends to a button, unlike a menu
        delete.keyEquivalentModifierMask = .command
        // Return cancels, because it is also the key that opened this question. A button
        // has only one key, so an unseen one passes Escape on.
        let cancel = alert.addButton(withTitle: "Cancel")
        cancel.keyEquivalent = "\r"
        let onEscape = NSButton(title: "", target: cancel, action: #selector(NSButton.performClick))
        onEscape.keyEquivalent = "\u{1b}"
        onEscape.isBordered = false
        onEscape.frame = .zero
        onEscape.refusesFirstResponder = true
        onEscape.setAccessibilityElement(false)
        alert.window.contentView?.addSubview(onEscape)
        return await alert.beginSheetModal(for: window) == .alertFirstButtonReturn
    }

    // MARK: Show in menu bar

    private func showMenuBar() {
        let isWanted = StatusItem.isWanted
        menuBar.state = isWanted ? .on : .off
        menuBarRow.show(isWanted ? nil : "Nab keeps running. Open it again and press ⌘, to get back to Settings.")
        fitHeight()
    }

    @objc private func toggleMenuBar() {
        StatusItem.isWanted = menuBar.state == .on
        showMenuBar()
        onMenuBarChange()
    }

    // MARK: Launch at login

    private func showLogin() {
        let state = LoginItem.state
        login.state = state == .on ? .on : .off
        loginRow.show(state == .needsApproval ? "Allow Nab in System Settings, under Login Items & Extensions." : nil)
        fitHeight()
    }

    @objc private func toggleLogin() {
        LoginItem.toggle()
        showLogin()
    }

    // MARK: Updates

    /// Also when an update gets ready while the window is open.
    func showUpdates() {
        guard let updater, let updatesRow else { return }
        updates.selectItem(at: updates.indexOfItem(withRepresentedObject: updater.track))
        updatesRow.show(Self.note(for: updater))
        fitHeight()
    }

    private static func note(for updater: Updater) -> String {
        if let update = updater.update {
            return "Nab \(update.version) is ready. It installs while you are away, or when you quit Nab."
        }
        let current = "You have Nab \(updater.version)."
        switch updater.track {
        case .stable:
            return updater.version.contains("-nightly") ? "\(current) The next stable version replaces it." : current
        case .nightly: return "\(current) Nightly versions come from the newest code and can have bugs."
        case .off: return "\(current) To look for a new one, choose Check for Updates… in the Nab menu."
        }
    }

    @objc private func chooseUpdates() {
        guard let track = updates.selectedItem?.representedObject as? Updater.Track else { return }
        updater?.track = track
        showUpdates()
    }
}

private extension Updater.Track {
    var label: String {
        switch self {
        case .stable: "Stable"
        case .nightly: "Nightly"
        case .off: "Off"
        }
    }
}

private extension Keep {
    var label: String {
        switch self {
        case .nothing: "Don't keep"
        case .day: "1 day"
        case .week: "1 week"
        case .month: "1 month"
        }
    }
}

// MARK: - Form

/// Works by keyboard alone. AppKit's own handling skips buttons when "Keyboard navigation" is off in System Settings.
private final class FormWindow: NSWindow {
    /// macOS makes the windows of an app resizable when that app captures the screen.
    override var styleMask: StyleMask {
        get { super.styleMask }
        set { super.styleMask = newValue.subtracting(.resizable) }
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type != .keyDown || !handle(event) { super.sendEvent(event) }
    }

    private func handle(_ event: NSEvent) -> Bool {
        switch (Int(event.keyCode), event.modifierFlags.intersection([.control, .option, .shift, .command])) {
        case (kVK_Tab, []), (kVK_DownArrow, []): selectNextKeyView(nil)
        case (kVK_Tab, .shift), (kVK_UpArrow, []): selectPreviousKeyView(nil)
        case (kVK_Escape, []): performClose(nil)
        case (kVK_Space, []), (kVK_Return, []), (kVK_ANSI_KeypadEnter, []):
            if !event.isARepeat { (firstResponder as? NSControl)?.performClick(nil) }
        default: return false
        }
        return true
    }
}

private final class FormPopUp: NSPopUpButton {
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }
    /// Lines its arrows up with the edges of the other controls.
    override var alignmentRectInsets: NSEdgeInsets {
        var insets = super.alignmentRectInsets
        insets.right += 6
        return insets
    }
}

private final class FormSwitch: NSSwitch {
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }
}

/// A name with small text under it, and a control on the right.
private final class FormRow: NSStackView {
    private static let width: CGFloat = 416

    let control: NSControl
    var isFocused = false {
        didSet { ring.isHidden = !isFocused }
    }

    /// Drawn here, because AppKit's own ring depends on "Keyboard navigation".
    private let ring = NSBox()
    private let note = NSTextField(wrappingLabelWithString: "")

    init(_ title: String, _ control: NSControl) {
        self.control = control
        super.init(frame: .zero)
        note.font = .systemFont(ofSize: 11)
        note.isSelectable = false
        note.isHidden = true
        let text = NSStackView(views: [NSTextField(labelWithString: title), note])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 1
        text.setHuggingPriority(.required, for: .vertical)
        addView(text, in: .leading)
        addView(control, in: .trailing)
        control.setContentHuggingPriority(.required, for: .horizontal)
        control.focusRingType = .none
        ring.boxType = .custom
        ring.borderColor = .keyboardFocusIndicatorColor
        ring.borderWidth = 3
        ring.cornerRadius = control is NSSwitch ? 11 : 9
        ring.isHidden = true
        ring.translatesAutoresizingMaskIntoConstraints = false
        addSubview(ring, positioned: .below, relativeTo: nil)
        NSLayoutConstraint.activate([
            ring.leadingAnchor.constraint(equalTo: control.leadingAnchor, constant: -3),
            ring.trailingAnchor.constraint(equalTo: control.trailingAnchor, constant: control is NSPopUpButton ? 6 : 3),
            ring.topAnchor.constraint(equalTo: control.topAnchor, constant: -3),
            ring.bottomAnchor.constraint(equalTo: control.bottomAnchor, constant: 3),
            widthAnchor.constraint(equalToConstant: Self.width),
            heightAnchor.constraint(greaterThanOrEqualToConstant: 45),
            heightAnchor.constraint(greaterThanOrEqualTo: text.heightAnchor, constant: 14),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ text: String?, isWarning: Bool = false) {
        note.stringValue = text ?? ""
        note.isHidden = text == nil
        note.textColor = isWarning ? .warning : .secondaryLabelColor
        note.preferredMaxLayoutWidth = Self.width - 12 - control.fittingSize.width
        control.setAccessibilityHelp(text)
    }

    /// The rows in one rounded group, with a line between each two.
    static func group(_ rows: [FormRow]) -> NSView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.spacing = 0
        for row in rows {
            if row != rows.first {
                let line = NSBox()
                line.boxType = .separator
                stack.addArrangedSubview(line)
            }
            stack.addArrangedSubview(row)
        }
        let box = NSBox()
        box.boxType = .custom
        box.cornerRadius = 12
        box.borderWidth = 0
        box.fillColor = .quaternarySystemFill
        let content = NSView()
        for (view, parent, margins) in [(stack, box, CGSize(width: 12, height: 0)), (box, content, CGSize(width: 20, height: 20))] {
            view.translatesAutoresizingMaskIntoConstraints = false
            parent.addSubview(view)
            NSLayoutConstraint.activate([
                view.leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: margins.width),
                view.trailingAnchor.constraint(equalTo: parent.trailingAnchor, constant: -margins.width),
                view.topAnchor.constraint(equalTo: parent.topAnchor, constant: margins.height),
                view.bottomAnchor.constraint(equalTo: parent.bottomAnchor, constant: -margins.height),
            ])
        }
        return content
    }
}

private extension NSColor {
    /// Orange mixed with the text colour, because plain orange is too pale for small text on white.
    static let warning = NSColor(name: nil) { appearance in
        var color = NSColor.systemOrange
        appearance.performAsCurrentDrawingAppearance {
            color = color.blended(withFraction: 0.35, of: .textColor) ?? color
        }
        return color
    }
}
