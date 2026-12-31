import AppKit
import Carbon.HIToolbox

/// Shows a frozen display and reports the area dragged on it, or nil when cancelled.
final class SelectionOverlay: NSPanel {
    init(display: FrozenDisplay, onFinish: @escaping (Selection?) -> Void) {
        super.init(
            contentRect: display.frame, styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false
        )
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        animationBehavior = .none
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        hasShadow = false
        contentView = SelectionView(display: display, onFinish: onFinish)
        initialFirstResponder = contentView
        setFrame(display.frame, display: false)
    }

    override var canBecomeKey: Bool { true }
}

private final class SelectionView: NSView {
    private let display: FrozenDisplay
    private let onFinish: (Selection?) -> Void

    private var dragStart: CGPoint?
    private var selection: Selection?

    private let dim = CAShapeLayer()
    private let border = CALayer()
    private let label: SizeLabel

    init(display: FrozenDisplay, onFinish: @escaping (Selection?) -> Void) {
        self.display = display
        self.onFinish = onFinish
        label = SizeLabel(scale: display.scale)
        super.init(frame: CGRect(origin: .zero, size: display.frame.size))

        let still = CALayer()
        still.contents = display.image
        still.frame = bounds
        layer = still
        wantsLayer = true

        dim.frame = bounds
        dim.fillRule = .evenOdd
        dim.fillColor = NSColor.black.withAlphaComponent(0.35).cgColor
        border.borderColor = .white
        border.borderWidth = 1 / display.scale
        for overlay in [dim, border, label.layer] {
            overlay.isHidden = true
            still.addSublayer(overlay)
        }

        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.activeAlways, .inVisibleRect, .cursorUpdate, .mouseMoved], owner: self
        ))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func cursorUpdate(with event: NSEvent) { NSCursor.crosshair.set() }
    override func mouseMoved(with event: NSEvent) { NSCursor.crosshair.set() }

    override func mouseDown(with event: NSEvent) {
        dragStart = screenPoint(of: event)
    }

    override func mouseDragged(with event: NSEvent) {
        track(event)
    }

    override func mouseUp(with event: NSEvent) {
        guard dragStart != nil else { return }
        track(event)
        onFinish(selection)
    }

    override func rightMouseDown(with event: NSEvent) { onFinish(nil) }

    // Every key stays here, so nothing is typed into the app hidden behind the still.
    override func keyDown(with event: NSEvent) {
        if Int(event.keyCode) == kVK_Escape { onFinish(nil) }
    }

    private func screenPoint(of event: NSEvent) -> CGPoint {
        window?.convertPoint(toScreen: event.locationInWindow) ?? event.locationInWindow
    }

    private func track(_ event: NSEvent) {
        guard let dragStart else { return }
        let pointer = screenPoint(of: event)
        selection = Selection(from: dragStart, to: pointer, on: display.frame, scale: display.scale)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for overlay in [dim, border, label.layer] { overlay.isHidden = selection == nil }
        if let selection {
            let path = CGMutablePath()
            path.addRect(bounds)
            path.addRect(selection.rect)
            dim.path = path
            border.frame = selection.rect.insetBy(dx: -border.borderWidth, dy: -border.borderWidth)
            let local = pointer.clamped(to: display.frame)
            label.show(
                "\(Int(selection.pixels.width)) × \(Int(selection.pixels.height))",
                near: CGPoint(x: local.x - display.frame.minX, y: local.y - display.frame.minY),
                in: bounds
            )
        }
        CATransaction.commit()
    }
}

private struct SizeLabel {
    private static let gap: CGFloat = 12
    private static let padding = CGSize(width: 6, height: 3)

    let layer = CALayer()
    private let text = CATextLayer()

    init(scale: CGFloat) {
        layer.backgroundColor = NSColor.black.withAlphaComponent(0.75).cgColor
        layer.cornerRadius = 4
        text.contentsScale = scale
        layer.addSublayer(text)
    }

    func show(_ string: String, near pointer: CGPoint, in bounds: CGRect) {
        let string = NSAttributedString(string: string, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
            .foregroundColor: NSColor.white,
        ])
        let textSize = string.size()
        let size = CGSize(
            width: ceil(textSize.width) + 2 * Self.padding.width,
            height: ceil(textSize.height) + 2 * Self.padding.height
        )

        var origin = CGPoint(x: pointer.x + Self.gap, y: pointer.y - Self.gap - size.height)
        if origin.x + size.width > bounds.maxX { origin.x = pointer.x - Self.gap - size.width }
        if origin.y < bounds.minY { origin.y = pointer.y + Self.gap }

        layer.frame = CGRect(origin: CGPoint(x: origin.x.rounded(), y: origin.y.rounded()), size: size)
        text.string = string
        text.frame = CGRect(origin: .zero, size: size).insetBy(dx: Self.padding.width, dy: Self.padding.height)
    }
}
