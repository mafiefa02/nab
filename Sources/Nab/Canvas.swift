import AppKit

/// The picture and its marks, placed where the picture was taken from.
final class Canvas: NSView {
    private let picture: Picture
    var marks: [Mark] = [] {
        didSet { if marks != oldValue { needsDisplay = true } }
    }

    init(_ picture: Picture) {
        self.picture = picture
        super.init(frame: picture.rect)
        wantsLayer = true
        clipsToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    // Shows the very image that would be copied, so the two cannot differ.
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        layer?.contents = Markup.render(picture, marks: marks)
    }

    // Only the text field inside takes the mouse. Everything else goes to the stage.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === self ? nil : hit
    }
}

/// Takes typing for a text mark. It shows only the caret and the selection:
/// the canvas draws the letters, so they look the same before and after.
final class TextField: NSTextView {
    var onReturn: () -> Void = {}
    var onEscape: () -> Void = {}
    private var wasComposing = false
    // Otherwise every text shares the window's, and undo in one reaches into the last.
    private let ownUndoManager = UndoManager()
    override var undoManager: UndoManager? { ownUndoManager }

    convenience init(_ string: String, _ colour: Colour) {
        self.init(frame: .zero)
        isRichText = false
        allowsUndo = true
        drawsBackground = false
        textContainerInset = .zero
        textContainer?.lineFragmentPadding = 0
        textContainer?.widthTracksTextView = false
        textContainer?.size = CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isContinuousSpellCheckingEnabled = false
        self.string = string
        selectedTextAttributes = [.backgroundColor: NSColor.selectedTextBackgroundColor.withAlphaComponent(0.4)]
        setAccessibilityLabel("Text")
        show(colour)
        setSelectedRange(NSRange(location: string.utf16.count, length: 0))
    }

    func show(_ colour: Colour) {
        var clear = Markup.attributes(colour)
        clear[.foregroundColor] = NSColor.clear
        typingAttributes = clear
        textStorage?.setAttributes(clear, range: NSRange(location: 0, length: string.utf16.count))
        let caret = NSColor(cgColor: colour.cgColor) ?? .red
        insertionPointColor = caret
        markedTextAttributes = [
            .underlineStyle: NSUnderlineStyle.single.rawValue, .underlineColor: caret,
            .foregroundColor: NSColor.clear,
        ]
    }

    // AppKit does not report half-typed characters as a change, but they must be drawn too.
    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        delegate?.textDidChange?(Notification(name: NSText.didChangeNotification, object: self))
    }

    // Return and Escape first settle a half-typed character. Input methods keep
    // those keys to themselves, but an accent key passes them on as well.
    override func keyDown(with event: NSEvent) {
        wasComposing = hasMarkedText()
        super.keyDown(with: event)
        wasComposing = false
    }

    override func doCommand(by selector: Selector) {
        switch selector {
        case #selector(insertNewline(_:)) where NSApp.currentEvent?.modifierFlags.contains(.shift) != true:
            if !wasComposing { onReturn() }
        case #selector(cancelOperation(_:)), #selector(complete(_:)):
            if !wasComposing { onEscape() }
        case #selector(insertTab(_:)), #selector(insertBacktab(_:)):
            break
        default:
            super.doCommand(by: selector)
        }
    }

    override func rightMouseDown(with event: NSEvent) {}
}
