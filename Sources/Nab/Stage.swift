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
        let frames = screen.displays.map(\.frame)
        overlays = screen.displays.map { display in Overlay(display: display, beside: frames.filter { $0 != display.frame }) }
        self.onCancel = onCancel
        keyboard = KeyboardPointer(displays: frames)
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

    /// Lights up a global rect, which may cross displays, and dims the rest. Nil dims everything.
    func highlight(_ target: CGRect?, as subject: Subject, cornerRadius: CGFloat = 0) {
        for overlay in overlays { overlay.view.highlight(target, as: subject, cornerRadius: cornerRadius) }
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

    init(display: FrozenDisplay, beside others: [CGRect]) {
        view = OverlayView(display: display, beside: others)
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
    /// The frames of the other displays.
    private let others: [CGRect]
    private let scale: CGFloat
    private let still: CGImage
    private let comfort = Comfort.current
    private let dim = CALayer()
    /// The bright part: a piece of the still, or a window's own picture.
    private let lit = CALayer()
    /// Coloured light on the edge of the display, while nothing is lit.
    private let edge = CAGradientLayer()
    /// The dark line outside the ring.
    private let outline = CALayer()
    /// The white ring.
    private let border = CALayer()
    /// The coloured ring and its glow.
    private let light = CAGradientLayer()
    /// The dark line between the target and the ring.
    private let keyline = CALayer()
    private let label: Label
    private var ring: Ring?
    private var hasEntered = false

    private struct Ring {
        let hole: CGRect
        let inward: Sides
        let light: LightStyle
    }

    fileprivate init(display: FrozenDisplay, beside others: [CGRect]) {
        origin = display.frame.origin
        self.others = others
        scale = display.scale
        still = display.image
        label = Label(scale: display.scale)
        super.init(frame: CGRect(origin: .zero, size: display.frame.size))

        let base = CALayer()
        base.contents = still
        base.frame = bounds
        layer = base
        wantsLayer = true

        dim.frame = bounds
        dim.backgroundColor = NSColor.black.withAlphaComponent(comfort.increasesContrast ? 0.6 : 0.5).cgColor
        lit.masksToBounds = true
        lit.cornerCurve = .continuous
        lit.magnificationFilter = .nearest
        edge.frame = bounds
        for lines in [outline, border, keyline] { lines.cornerCurve = .continuous }
        outline.borderColor = .black
        border.borderColor = .white
        keyline.borderColor = NSColor.black.withAlphaComponent(0.6).cgColor
        keyline.borderWidth = LightStyle.keyline
        if comfort.increasesContrast {
            edge.borderColor = .white
            edge.borderWidth = 5
        } else {
            for colours in [edge, light] {
                colours.colors = [Brand.lime.cgColor, Brand.mint.cgColor]
                colours.startPoint = CGPoint(x: 0, y: 1)
                colours.endPoint = CGPoint(x: 1, y: 0)
                colours.mask = CALayer()
                colours.mask?.contentsScale = scale
            }
            show(LightMask.mask(.display, scale: scale), on: edge)
            edge.mask?.frame = bounds
        }
        for overlay in [dim, lit, edge, outline, border, light, keyline, label.layer] { base.addSublayer(overlay) }
        label.layer.isHidden = true

        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.activeAlways, .inVisibleRect, .cursorUpdate, .mouseMoved], owner: self
        ))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    fileprivate func highlight(_ target: CGRect?, as subject: Subject, cornerRadius: CGFloat) {
        withoutAnimation {
            // The light lands at once when the pointer moves on before it has closed in.
            for layer in [edge, outline, border, light, light.mask, keyline] { layer?.removeAllAnimations() }
            label.layer.isHidden = true
            let isEdgeLit = subject == .window && (target == nil || comfort.increasesContrast)
            edge.opacity = !isEdgeLit ? 0 : comfort.increasesContrast ? 1 : Self.edgeAtRest
            let part = target.map { $0.offsetBy(dx: -origin.x, dy: -origin.y).intersection(bounds) } ?? .null
            lit.isHidden = part.isEmpty || subject == .picture
            for layer in [outline, border, light, keyline] { layer.isHidden = part.isEmpty }
            if let target, !part.isEmpty {
                lit.contents = still
                lit.contentsRect = CGRect(
                    x: part.minX / bounds.width, y: part.minY / bounds.height,
                    width: part.width / bounds.width, height: part.height / bounds.height
                )
                lit.frame = part
                lit.cornerRadius = cornerRadius
                surround(target, as: subject, cornerRadius: cornerRadius)
            }
            if !hasEntered { enter() }
            hasEntered = true
        }
    }

    /// Swaps the lit piece of the still for a window's own picture. The light stays where it is, or on its way.
    func show(_ picture: Picture) {
        withoutAnimation {
            lit.contents = picture.image
            lit.contentsRect = CGRect(x: 0, y: 0, width: 1, height: 1)
            lit.frame = picture.rect
            lit.cornerRadius = 0
            round(picture.cornerRadius)
        }
    }

    private func surround(_ target: CGRect, as subject: Subject, cornerRadius: CGFloat) {
        let style = LightStyle.of(subject, increasesContrast: comfort.increasesContrast)
        let place = LightPlace(around: target, on: bounds.offsetBy(dx: origin.x, dy: origin.y), beside: others, reach: style.reach)
        let hole = place.hole.offsetBy(dx: -origin.x, dy: -origin.y)
        func put(_ line: CALayer, width: CGFloat, upTo outset: CGFloat) {
            line.frame = hole.insetBy(dx: -outset, dy: -outset)
            line.borderWidth = width
        }
        put(keyline, width: LightStyle.keyline, upTo: LightStyle.keyline)
        put(border, width: style.ring, upTo: LightStyle.keyline + style.ring)
        put(outline, width: style.outline, upTo: style.reach)
        border.isHidden = subject != .picture && !comfort.increasesContrast
        light.opacity = subject == .picture ? 0 : 1
        if subject == .picture, !comfort.increasesContrast { light.add(animation("opacity", from: 1, for: 0.16, Self.easeOut), forKey: nil) }
        // On its way out, the light is still that of what was picked.
        ring = Ring(hole: hole, inward: place.inward, light: subject == .picture ? ring?.light ?? style : style)
        round(cornerRadius)
    }

    private func round(_ cornerRadius: CGFloat) {
        guard let ring else { return }
        let radius = LightMask.radius(cornerRadius, fitting: ring.hole.size)
        for line in [outline, border, keyline] {
            line.cornerRadius = radius == 0 ? 0 : radius + ring.hole.minX - line.frame.minX
        }
        guard !comfort.increasesContrast else { return }
        let mask = mask(ring.light, of: ring, radius: radius)
        light.frame = ring.hole.insetBy(dx: -(mask?.margin ?? 0), dy: -(mask?.margin ?? 0))
        light.mask?.frame = light.bounds
        show(mask, on: light)
        // On its way, the light turns from one picture into another, and both need the same corners.
        if let change = light.mask?.animation(forKey: Self.calming)?.copy() as? CABasicAnimation,
           let strong = self.mask(.entering, of: ring, radius: radius) {
            change.fromValue = strong.image
            light.mask?.add(change, forKey: Self.calming)
        }
    }

    private func mask(_ style: LightStyle, of ring: Ring, radius: CGFloat) -> LightMask? {
        // A small target has no room for a glow that goes inwards.
        let hasRoom = min(ring.hole.width, ring.hole.height) > 2 * style.spread
        return LightMask.mask(style, radius: radius, inward: hasRoom ? ring.inward : [], scale: scale)
    }

    private func show(_ mask: LightMask?, on light: CALayer) {
        light.mask?.contents = mask?.image
        light.mask?.contentsCenter = mask?.center ?? CGRect(x: 0, y: 0, width: 1, height: 1)
    }

    // MARK: Entrance

    private static let easeOut = CAMediaTimingFunction(controlPoints: 0.23, 1, 0.32, 1)
    private static let easeInOut = CAMediaTimingFunction(controlPoints: 0.77, 0, 0.175, 1)
    private static let entrance = 0.28
    /// The change of the light around the target from strong to calm, which `round` has to find again.
    private static let calming = "calming"
    /// The light on the edge of the display is strong when a capture starts, and calm when it stays.
    private static let edgeAtRest: Float = 0.6

    /// Once per capture, strong light closes in from the edge of the display onto the target and calms down there, so that
    /// nobody misses that it began. Without a target it only calms down.
    private func enter() {
        if !comfort.increasesContrast {
            if comfort.reducesMotion {
                let fade = CAKeyframeAnimation(keyPath: "opacity")
                fade.values = [1, 1, edge.opacity]
                fade.keyTimes = [0, 0.5, 1]
                fade.duration = 0.5
                edge.add(fade, forKey: nil)
            } else {
                edge.add(animation("opacity", from: 1, for: Self.entrance, Self.easeInOut), forKey: nil)
            }
        }
        guard !comfort.reducesMotion, let ring else { return }
        let hole = ring.hole
        let start = bounds.insetBy(dx: 4, dy: 4)
        for layer in [outline, border, light, keyline] {
            let far = CGRect(
                x: start.minX + layer.frame.minX - hole.minX, y: start.minY + layer.frame.minY - hole.minY,
                width: start.width + layer.frame.width - hole.width, height: start.height + layer.frame.height - hole.height
            )
            travel(layer, from: far)
            if let mask = layer.mask { travel(mask, from: CGRect(origin: .zero, size: far.size)) }
        }
        if let strong = mask(.entering, of: ring, radius: max(0, keyline.cornerRadius - LightStyle.keyline)) {
            light.mask?.add(animation("contents", from: strong.image, for: Self.entrance, Self.easeInOut), forKey: Self.calming)
        }
    }

    private func travel(_ layer: CALayer, from frame: CGRect) {
        layer.add(animation("position", from: CGPoint(x: frame.midX, y: frame.midY), for: Self.entrance, Self.easeInOut), forKey: nil)
        layer.add(animation("bounds", from: CGRect(origin: .zero, size: frame.size), for: Self.entrance, Self.easeInOut), forKey: nil)
    }

    private func animation(_ key: String, from value: Any, for duration: Double, _ curve: CAMediaTimingFunction) -> CABasicAnimation {
        let animation = CABasicAnimation(keyPath: key)
        animation.fromValue = value
        animation.duration = duration
        animation.timingFunction = curve
        return animation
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
