import AppKit
import Carbon.HIToolbox

/// Whoever is in charge of the frozen screen: the picker, then the editor.
/// All points are global AppKit coordinates.
protocol StageInput: AnyObject {
    /// Whether leaving would lose work. If so, right click does nothing and Escape first drops a drag.
    var holdsWork: Bool { get }
    /// Whether a press, by mouse or Space, is under way. Kept only here, so nothing can disagree with it.
    var isPressed: Bool { get }
    func press(at point: CGPoint)
    func move(to point: CGPoint)
    func release(at point: CGPoint)
    func cancelPress()
    func keyDown(_ event: NSEvent)
    /// A key pressed with ⌘. There is no main menu to handle these.
    /// Returns false to let the text field have it.
    func command(_ event: NSEvent) -> Bool
}

/// The frozen screen: one overlay per display, sharing one stream of input.
final class Stage {
    let overlays: [Overlay]
    weak var input: (any StageInput)?
    private let windows: WindowPictures
    private let onCancel: () -> Void
    fileprivate let keyboard: KeyboardPointer

    /// The windows' own pictures are taken only while the stage is open.
    init(_ screen: FrozenScreen, onCancel: @escaping () -> Void) {
        windows = screen.windows
        windows.start()
        overlays = screen.displays.map(Overlay.init)
        self.onCancel = onCancel
        keyboard = KeyboardPointer(displays: screen.displays.map(\.frame))
        keyboard.onMove = { [weak self] in self?.pointerMoved(to: $0) }
        keyboard.onSpace = { [weak self] point in
            guard let input = self?.input else { return }
            if input.isPressed { input.release(at: point) } else { input.press(at: point) }
        }
        for overlay in overlays {
            overlay.view.stage = self
            overlay.orderFrontRegardless()
        }
        let pointed = overlays.map(\.frame).display(at: NSEvent.mouseLocation)
        (overlays.first { $0.frame == pointed } ?? overlays.first)?.makeKey()
        NSCursor.crosshair.set()
    }

    func overlay(for display: FrozenDisplay) -> Overlay {
        overlays.first { $0.frame == display.frame } ?? overlays[0]
    }

    /// Outlines a global rect, which may cross displays, and dims the rest. Nil shows the plain still.
    /// With `dimmed`, the rect is dimmed too, for a picture that is drawn on top of it.
    func highlight(_ target: CGRect?, cornerRadius: CGFloat = 0, dimmed: Bool = false) {
        for overlay in overlays { overlay.view.highlight(target, cornerRadius: cornerRadius, dimmed: dimmed) }
    }

    /// Call when keys start to mean something else, or a held arrow would carry on.
    func stopMoving() { keyboard.stopMoving() }

    /// Out of sight at once, with everything kept, in case it has to come back.
    func hide() {
        for overlay in overlays { overlay.orderOut(nil) }
        CATransaction.flush() // or they stay visible until the work that follows is done
    }

    func show() {
        for overlay in overlays { overlay.orderFrontRegardless() }
    }

    func close() {
        windows.cancel()
        input = nil
        keyboard.stopMoving()
        hide()
    }

    fileprivate func mouseDown(at point: CGPoint) {
        keyboard.mouseMoved()
        input?.press(at: point)
    }

    fileprivate func mouseMoved(to point: CGPoint) {
        keyboard.mouseMoved()
        input?.move(to: point)
    }

    fileprivate func mouseUp(at point: CGPoint) { input?.release(at: point) }

    private func pointerMoved(to point: CGPoint) {
        for overlay in overlays where overlay.frame == overlays.map(\.frame).display(at: point) {
            overlay.view.showCursor(at: point - overlay.frame.origin)
        }
        input?.move(to: point)
    }

    fileprivate func rightMouseDown() {
        if input?.holdsWork != true { onCancel() }
    }

    fileprivate func keyDown(_ event: NSEvent) {
        if keyboard.keyDown(event) { return }
        if Int(event.keyCode) == kVK_Escape {
            let isMouseDrag = NSEvent.pressedMouseButtons & 1 == 1
            if let input, input.isPressed, input.holdsWork || !isMouseDrag {
                input.cancelPress()
            } else {
                onCancel()
            }
        } else {
            input?.keyDown(event)
        }
    }

    fileprivate func keyUp(_ event: NSEvent) { keyboard.keyUp(event) }
}

final class Overlay: NSPanel {
    let view: OverlayView

    init(display: FrozenDisplay) {
        view = OverlayView(display: display)
        super.init(
            contentRect: display.frame, styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false
        )
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        animationBehavior = .none
        hidesOnDeactivate = false
        canHide = false // or showing it would bring back Nab's other windows after ⌘H
        isReleasedWhenClosed = false
        hasShadow = false
        contentView = view
        initialFirstResponder = view
        setFrame(display.frame, display: false)
    }

    override var canBecomeKey: Bool { true }

    override func resignKey() {
        super.resignKey()
        view.stage?.keyboard.stopMoving()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.type == .keyDown, event.modifierFlags.contains(.command) else { return false }
        return view.stage?.input?.command(event) ?? true
    }
}

final class OverlayView: NSView {
    fileprivate weak var stage: Stage?

    private let origin: CGPoint
    private let still: CGImage
    private let dim = CALayer()
    /// The bright part: a piece of the still, or a window's own picture.
    private let lit = CALayer()
    private let border = CALayer()
    private let label: Label

    fileprivate init(display: FrozenDisplay) {
        origin = display.frame.origin
        still = display.image
        label = Label(scale: display.scale)
        super.init(frame: CGRect(origin: .zero, size: display.frame.size))

        let base = CALayer()
        base.contents = still
        base.frame = bounds
        layer = base
        wantsLayer = true

        dim.frame = bounds
        dim.backgroundColor = NSColor.black.withAlphaComponent(0.35).cgColor
        lit.masksToBounds = true
        lit.cornerCurve = .continuous
        lit.magnificationFilter = .nearest
        border.cornerCurve = .continuous
        border.borderColor = .white
        border.borderWidth = 1 / display.scale
        for overlay in [dim, lit, border, label.layer] {
            overlay.isHidden = true
            base.addSublayer(overlay)
        }

        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.activeAlways, .inVisibleRect, .cursorUpdate, .mouseMoved], owner: self
        ))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    fileprivate func highlight(_ target: CGRect?, cornerRadius: CGFloat, dimmed: Bool) {
        withoutAnimation {
            let part = target.map { $0.offsetBy(dx: -origin.x, dy: -origin.y).intersection(bounds) } ?? .null
            label.layer.isHidden = true
            dim.isHidden = target == nil
            lit.isHidden = part.isEmpty || dimmed
            border.isHidden = part.isEmpty
            guard !part.isEmpty else { return }
            lit.contents = still
            lit.contentsRect = CGRect(
                x: part.minX / bounds.width, y: part.minY / bounds.height,
                width: part.width / bounds.width, height: part.height / bounds.height
            )
            lit.frame = part
            lit.cornerRadius = cornerRadius
            outline(part, cornerRadius: cornerRadius)
        }
    }

    /// Swaps the lit piece of the still for a window's own picture.
    func show(_ picture: Picture) {
        withoutAnimation {
            lit.contents = picture.image
            lit.contentsRect = CGRect(x: 0, y: 0, width: 1, height: 1)
            lit.frame = picture.rect
            lit.cornerRadius = 0
            outline(picture.rect, cornerRadius: picture.cornerRadius)
        }
    }

    private func outline(_ rect: CGRect, cornerRadius: CGFloat) {
        border.frame = rect.insetBy(dx: -border.borderWidth, dy: -border.borderWidth)
        border.cornerRadius = cornerRadius == 0 ? 0 : cornerRadius + border.borderWidth
    }

    func showSize(of selection: Selection, near pointer: CGPoint) {
        withoutAnimation {
            label.layer.isHidden = false
            let pointer = (pointer - origin).clamped(to: bounds)
            let text = "\(Int(selection.pixels.width)) × \(Int(selection.pixels.height))"
            label.show(text) { size in
                let gap: CGFloat = 12
                let fitsRight = pointer.x + gap + size.width <= bounds.maxX
                let fitsBelow = pointer.y - gap - size.height >= bounds.minY
                return CGPoint(
                    x: fitsRight ? pointer.x + gap : pointer.x - gap - size.width,
                    y: fitsBelow ? pointer.y - gap - size.height : pointer.y + gap
                )
            }
        }
    }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func cursorUpdate(with event: NSEvent) { showCursor(at: event.locationInWindow) }

    fileprivate func showCursor(at point: CGPoint) {
        switch hitTest(point) {
        case self: NSCursor.crosshair.set()
        case is NSTextView: NSCursor.iBeam.set()
        default: NSCursor.arrow.set()
        }
    }

    override func mouseDown(with event: NSEvent) { stage?.mouseDown(at: globalPoint(of: event)) }
    override func mouseDragged(with event: NSEvent) { stage?.mouseMoved(to: globalPoint(of: event)) }
    override func mouseUp(with event: NSEvent) { stage?.mouseUp(at: globalPoint(of: event)) }
    override func rightMouseDown(with event: NSEvent) { stage?.rightMouseDown() }
    override func mouseMoved(with event: NSEvent) {
        showCursor(at: event.locationInWindow)
        stage?.mouseMoved(to: globalPoint(of: event))
    }

    // Every key stays here, so nothing is typed into the app hidden behind the still.
    override func keyDown(with event: NSEvent) { stage?.keyDown(event) }
    override func keyUp(with event: NSEvent) { stage?.keyUp(event) }

    private func globalPoint(of event: NSEvent) -> CGPoint {
        event.locationInWindow + origin
    }
}
