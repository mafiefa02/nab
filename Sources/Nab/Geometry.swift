import CoreGraphics

nonisolated extension CGPoint {
    func clamped(to rect: CGRect) -> CGPoint {
        CGPoint(
            x: min(max(x, rect.minX), rect.maxX),
            y: min(max(y, rect.minY), rect.maxY)
        )
    }

    func distance(to other: CGPoint) -> CGFloat {
        hypot(other.x - x, other.y - y)
    }

    static func + (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x + b.x, y: a.y + b.y) }
    static func - (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x - b.x, y: a.y - b.y) }
}

nonisolated extension CGRect {
    init(from a: CGPoint, to b: CGPoint) {
        self.init(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    var area: CGFloat { isNull ? 0 : width * height }

    /// Whether a pointer at this position is on this display or window. The top
    /// edge counts and the bottom one does not, because AppKit places the pointer that way.
    func holds(_ point: CGPoint) -> Bool {
        minX <= point.x && point.x < maxX && minY < point.y && point.y <= maxY
    }

    /// Moved so that enough of it to grab stays inside `bounds`.
    func reachable(in bounds: CGRect, by margin: CGFloat = 20) -> CGRect {
        let (x, y) = (min(margin, width, bounds.width), min(margin, height, bounds.height))
        var moved = self
        moved.origin.x = min(max(minX, bounds.minX + x - width), bounds.maxX - x)
        moved.origin.y = min(max(minY, bounds.minY + y - height), bounds.maxY - y)
        return moved
    }

    /// Moved next to `other` if they overlap, on the side with more room, and always whole inside `bounds`.
    func beside(_ other: CGRect, in bounds: CGRect, gap: CGFloat) -> CGRect {
        guard intersects(other) else { return self }
        let isLeft = other.minX - bounds.minX > bounds.maxX - other.maxX
        var moved = self
        moved.origin.x = min(max(isLeft ? other.minX - gap - width : other.maxX + gap, bounds.minX), bounds.maxX - width)
        moved.origin.y = min(max(minY, bounds.minY), bounds.maxY - height)
        return moved
    }
}

nonisolated extension [CGRect] {
    /// The display that holds a point, or the nearest one. Everything that asks must ask here.
    func display(at point: CGPoint) -> CGRect? {
        first { $0.holds(point) }
            ?? self.min { point.distance(to: point.clamped(to: $0)) < point.distance(to: point.clamped(to: $1)) }
    }
}
