import CoreGraphics

/// A held mouse button (or Space). It becomes a drag once it has moved far
/// enough, and stays one even if the pointer comes back to where it started.
nonisolated struct Press: Equatable {
    static let minimumDrag: CGFloat = 3

    let start: CGPoint
    private(set) var current: CGPoint
    private(set) var isDrag = false

    init(at point: CGPoint) {
        start = point
        current = point
    }

    mutating func move(to point: CGPoint) {
        current = point
        if start.distance(to: point) >= Self.minimumDrag { isDrag = true }
    }
}
