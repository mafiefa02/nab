import AppKit
import Carbon.HIToolbox

/// How far the pointer travels while arrow keys are held. The first press moves
/// one point. After a short wait it speeds up, crossing 1440 pt in about 1.5 s.
nonisolated struct ArrowMotion {
    enum Arrow { case left, right, up, down }

    static let step: CGFloat = 1
    static let jump: CGFloat = 50
    private static let wait: TimeInterval = 0.2
    private static let acceleration: CGFloat = 1700
    private static let topSpeed: CGFloat = 2400

    private(set) var held: Set<Arrow> = []
    private var heldFor: TimeInterval = 0

    mutating func press(_ arrow: Arrow) { held.insert(arrow) }

    mutating func release(_ arrow: Arrow) {
        held.remove(arrow)
        if held.isEmpty { heldFor = 0 }
    }

    /// The movement for the next slice of time.
    mutating func advance(by time: TimeInterval) -> CGPoint {
        heldFor += time
        let speed = min(max(0, heldFor - Self.wait) * Self.acceleration, Self.topSpeed)
        return held.reduce(.zero) { $0 + Self.offset($1, by: speed * time) }
    }

    static func offset(_ arrow: Arrow, by distance: CGFloat) -> CGPoint {
        switch arrow {
        case .left: CGPoint(x: -distance, y: 0)
        case .right: CGPoint(x: distance, y: 0)
        case .up: CGPoint(x: 0, y: distance)
        case .down: CGPoint(x: 0, y: -distance)
        }
    }
}

/// Lets the arrow keys move the real pointer and Space act as its button.
final class KeyboardPointer {
    var onPress: (CGPoint) -> Void = { _ in }
    var onMove: (CGPoint) -> Void = { _ in }
    var onRelease: (CGPoint) -> Void = { _ in }

    private(set) var isPressed = false
    private let displays: [CGRect]
    private var motion = ArrowMotion()
    private var timer: Timer?
    private var lastTick = Date()
    /// Where the pointer is meant to be. It can sit on a display's far edge, which the real one never reaches.
    private var target: CGPoint?

    init(displays: [CGRect]) { self.displays = displays }

    /// Returns false for keys it has no use for.
    func keyDown(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags
        guard flags.isDisjoint(with: [.command, .option, .control]) else { return false }
        if Int(event.keyCode) == kVK_Space {
            if !event.isARepeat, NSEvent.pressedMouseButtons == 0 { togglePress() }
            return true
        }
        guard let arrow = Self.arrow(event) else { return false }
        if flags.contains(.shift) {
            move(by: ArrowMotion.offset(arrow, by: ArrowMotion.jump))
        } else if !event.isARepeat {
            move(by: ArrowMotion.offset(arrow, by: ArrowMotion.step))
            motion.press(arrow)
            startTimer()
        }
        return true
    }

    func keyUp(_ event: NSEvent) {
        guard let arrow = Self.arrow(event) else { return }
        motion.release(arrow)
        if motion.held.isEmpty { stopMoving() }
    }

    /// The real mouse took over.
    func mouseMoved() { target = nil }

    func letGo() { isPressed = false }

    func stopMoving() {
        timer?.invalidate()
        timer = nil
        motion = ArrowMotion()
    }

    private func togglePress() {
        let point = target ?? NSEvent.mouseLocation
        isPressed.toggle()
        if isPressed { onPress(point) } else { onRelease(point) }
    }

    private func startTimer() {
        guard timer == nil else { return }
        lastTick = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 1 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func tick() {
        let now = Date()
        let offset = motion.advance(by: now.timeIntervalSince(lastTick))
        lastTick = now
        if offset != .zero { move(by: offset) }
    }

    private func move(by offset: CGPoint) {
        let from = target ?? NSEvent.mouseLocation
        let to = from + offset
        guard let display = displays.first(where: { $0.contains(to) }) ?? nearestDisplay(to: from) else { return }
        let point = to.clamped(to: display)
        target = point
        warp(to: point.clamped(to: CGRect(
            x: display.minX, y: display.minY + 1, width: display.width - 1, height: display.height - 1
        )))
        onMove(point)
    }

    private func nearestDisplay(to point: CGPoint) -> CGRect? {
        displays.min { point.distance(to: point.clamped(to: $0)) < point.distance(to: point.clamped(to: $1)) }
    }

    private func warp(to point: CGPoint) {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        CGWarpMouseCursorPosition(CGPoint(x: point.x, y: primaryHeight - point.y))
        // Without this macOS ignores the mouse for a quarter of a second after a warp.
        CGAssociateMouseAndMouseCursorPosition(1)
    }

    private static func arrow(_ event: NSEvent) -> ArrowMotion.Arrow? {
        switch Int(event.keyCode) {
        case kVK_LeftArrow: .left
        case kVK_RightArrow: .right
        case kVK_UpArrow: .up
        case kVK_DownArrow: .down
        default: nil
        }
    }
}
