import AppKit
import Carbon.HIToolbox

/// Marks up one picture in place. The only part of Nab that leads to the clipboard.
final class Editor: NSObject, StageInput, NSTextViewDelegate {
    private struct Typing {
        let field: TextField
        /// The mark being edited, or nil for a new one.
        let index: Int?
        let topLeft: CGPoint
        var style: MarkStyle
    }

    private enum Action {
        case draw(Tool)
        case text(index: Int)
        case reselect
        case none
    }

    private let picture: Picture
    private let stage: Stage
    private let canvas: Canvas
    private let onCopy: ([Mark]) -> Void
    private let onReselect: (Press) -> Void
    private lazy var toolbar = Toolbar(
        scale: picture.scale,
        onTool: { [weak self] in self?.choose($0) },
        onColour: { [weak self] in self?.nextColour() },
        onOutline: { [weak self] in self?.toggleOutline() },
        onCopy: { [weak self] in self?.finish() }
    )

    private var history = History()
    private var press: Press?
    private var action = Action.none
    /// What the marks would become if the current drag ended now.
    private var draft: [Mark]?
    private var typing: Typing?

    private var tool = Tool(rawValue: UserDefaults.standard.string(forKey: "tool") ?? "") ?? .text {
        didSet { UserDefaults.standard.set(tool.rawValue, forKey: "tool") }
    }
    private var colour = Colour(rawValue: UserDefaults.standard.string(forKey: "colour") ?? "") ?? .red {
        didSet { UserDefaults.standard.set(colour.rawValue, forKey: "colour") }
    }
    private var outlined = UserDefaults.standard.bool(forKey: "outlined") {
        didSet { UserDefaults.standard.set(outlined, forKey: "outlined") }
    }
    private var style: MarkStyle { MarkStyle(colour: colour, outlined: outlined) }

    init(
        _ picture: Picture, on stage: Stage,
        onCopy: @escaping ([Mark]) -> Void, onReselect: @escaping (Press) -> Void
    ) {
        self.picture = picture
        self.stage = stage
        self.onCopy = onCopy
        self.onReselect = onReselect
        canvas = Canvas(picture)
        super.init()

        let frame = picture.display.frame
        stage.highlight(picture.rect.offsetBy(dx: frame.minX, dy: frame.minY), as: .picture, cornerRadius: picture.cornerRadius)
        let overlay = stage.overlay(for: picture.display)
        overlay.view.addSubview(canvas)
        overlay.view.addSubview(toolbar)
        toolbar.setFrameOrigin(ToolbarPlacement.origin(
            for: toolbar.frame.size, target: picture.rect, in: overlay.view.bounds
        ))
        overlay.makeKey()
        refresh()
    }

    func close() {
        canvas.removeFromSuperview()
        toolbar.removeFromSuperview()
    }

    // MARK: Pointer

    let holdsWork = true
    var isPressed: Bool { press != nil }

    func press(at point: CGPoint) {
        endTyping()
        let local = local(point)
        // The mouse reaches the toolbar directly. This is Space with the pointer over it.
        if toolbar.press(at: point - picture.display.frame.origin) { return }
        press = Press(at: point)
        if !canvas.bounds.contains(local) {
            action = history.marks.isEmpty ? .reselect : .none
        } else if tool != .text {
            action = .draw(tool)
        } else if let index = textIndex(at: local) {
            action = .text(index: index)
        } else {
            // At once rather than on release, so a single Space is enough to start typing.
            press = nil
            beginTyping(at: local)
        }
    }

    func move(to point: CGPoint) {
        press?.move(to: point)
        guard let press, press.isDrag else { return }
        let start = local(press.start)
        let end = local(point).clamped(to: canvas.bounds)
        switch action {
        case .draw(let tool):
            draft = history.marks + [mark(tool, from: start, to: end)]
        case .text(let index):
            guard case .text(let string, let topLeft, let style) = history.marks[index] else { return }
            draft = history.marks
            let frame = Markup.textFrame(string, topLeft: topLeft + (end - start)).reachable(in: canvas.bounds)
            draft?[index] = .text(string, topLeft: CGPoint(x: frame.minX, y: frame.maxY), style)
        case .reselect:
            return onReselect(press)
        case .none:
            break
        }
        refresh()
    }

    func release(at point: CGPoint) {
        guard press != nil else { return }
        move(to: point)
        guard let press else { return }
        self.press = nil
        if let draft {
            history.commit(draft)
            self.draft = nil
        } else if case .text(let index) = action, !press.isDrag {
            beginTyping(editing: index)
        }
        refresh()
    }

    func cancelPress() {
        press = nil
        draft = nil
        refresh()
    }

    private func local(_ point: CGPoint) -> CGPoint {
        point - picture.display.frame.origin - picture.rect.origin
    }

    private func mark(_ tool: Tool, from start: CGPoint, to end: CGPoint) -> Mark {
        switch tool {
        case .arrow: .arrow(from: start, to: end, style)
        case .box: .box(CGRect(from: start, to: end), style)
        case .blur: .blur(CGRect(from: start, to: end))
        case .text: .text("", topLeft: end, style)
        }
    }

    private func textIndex(at point: CGPoint) -> Int? {
        history.marks.lastIndex {
            guard case .text(let string, let topLeft, _) = $0 else { return false }
            return Markup.textFrame(string, topLeft: topLeft).insetBy(dx: -4, dy: -2).contains(point)
        }
    }

    // MARK: Keys

    func keyDown(_ event: NSEvent) {
        let plain = event.modifierFlags.isDisjoint(with: [.shift, .command, .option, .control])
        guard plain, !event.isARepeat else { return }
        switch Int(event.keyCode) {
        case kVK_Return, kVK_ANSI_KeypadEnter: finish()
        case kVK_ANSI_1: choose(.text)
        case kVK_ANSI_2: choose(.arrow)
        case kVK_ANSI_3: choose(.box)
        case kVK_ANSI_4: choose(.blur)
        default:
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "c": nextColour()
            case "o": toggleOutline()
            default: break
            }
        }
    }

    func command(_ event: NSEvent) -> Bool {
        let textKeys = [kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow, kVK_Delete]
        if typing != nil, textKeys.contains(Int(event.keyCode)) { return false }
        let flags = event.modifierFlags.intersection([.shift, .command, .option, .control])
        switch (event.charactersIgnoringModifiers?.lowercased(), flags) {
        case ("c", .command): finish()
        case ("z", .command):
            if let typing { typing.field.undoManager?.undo() } else if press == nil { history.undo() }
        case ("z", [.command, .shift]):
            if let typing { typing.field.undoManager?.redo() } else if press == nil { history.redo() }
        case ("v", .command): typing?.field.pasteAsPlainText(nil)
        case ("a", .command): typing?.field.selectAll(nil)
        default: break
        }
        refresh()
        return true
    }

    // MARK: Commands

    private func choose(_ tool: Tool) {
        endTyping()
        self.tool = tool
        refresh()
    }

    private func nextColour() {
        colour = (typing?.style.colour ?? colour).next
        typing?.style.colour = colour
        typing?.field.show(colour)
        restyleDraft()
        refresh()
    }

    private func toggleOutline() {
        outlined = !(typing?.style.outlined ?? outlined)
        typing?.style.outlined = outlined
        restyleDraft()
        refresh()
    }

    /// A drag under way takes the new style at once, not at the next move of the mouse.
    private func restyleDraft() {
        if let press { move(to: press.current) }
    }

    private func finish() {
        endTyping()
        // What is seen is copied, so a drag that is under way counts as finished.
        if let draft { history.commit(draft) }
        cancelPress()
        stage.stopMoving()
        onCopy(history.marks)
    }

    /// Takes the keyboard back. A text being typed goes on where it was.
    func takeKeyboard() { stage.overlay(for: picture.display).makeKey() }

    private func refresh() {
        toolbar.show(tool, typing?.style ?? style)
        canvas.marks = draft ?? marksWithTyping()
        if let typing {
            var frame = Markup.textFrame(typing.field.string, topLeft: typing.topLeft)
            frame.size.width += 2 // room for the caret
            typing.field.frame = frame
        }
    }

    // MARK: Typing

    private func beginTyping(at point: CGPoint) {
        let height = Markup.textFrame("", topLeft: .zero).height
        begin(Typing(
            field: TextField("", colour), index: nil,
            topLeft: CGPoint(x: point.x, y: point.y + height / 2), style: style
        ))
    }

    private func beginTyping(editing index: Int) {
        guard case .text(let string, let topLeft, let style) = history.marks[index] else { return }
        begin(Typing(field: TextField(string, style.colour), index: index, topLeft: topLeft, style: style))
    }

    private func begin(_ new: Typing) {
        stage.stopMoving()
        typing = new
        new.field.delegate = self
        new.field.onReturn = { [weak self] in self?.finish() }
        new.field.onEscape = { [weak self] in self?.endTyping() }
        canvas.addSubview(new.field)
        new.field.window?.makeFirstResponder(new.field)
        refresh()
    }

    private func endTyping() {
        guard let typing else { return }
        history.commit(marksWithTyping())
        self.typing = nil
        typing.field.window?.makeFirstResponder(typing.field.window?.contentView)
        typing.field.removeFromSuperview()
        refresh()
    }

    private func marksWithTyping() -> [Mark] {
        guard let typing else { return history.marks }
        var marks = history.marks
        let string = typing.field.string
        let isEmpty = string.allSatisfy(\.isWhitespace)
        let mark = Mark.text(string, topLeft: typing.topLeft, typing.style)
        switch (typing.index, isEmpty) {
        case (let index?, true): marks.remove(at: index)
        case (let index?, false): marks[index] = mark
        case (nil, true): break
        case (nil, false): marks.append(mark)
        }
        return marks
    }

    func textDidChange(_ notification: Notification) { refresh() }
}
