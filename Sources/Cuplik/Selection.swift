import CoreGraphics

/// A dragged area on one display, snapped to that display's device pixels.
nonisolated struct Selection: Equatable {
    static let minimumDrag: CGFloat = 3

    /// Points from the display's bottom-left corner, for drawing.
    let rect: CGRect
    /// Pixels from the still's top-left corner, for cropping.
    let pixels: CGRect

    /// Takes global screen points. Returns nil when the drag is too small to be meant.
    init?(from start: CGPoint, to end: CGPoint, on display: CGRect, scale: CGFloat) {
        let start = start.clamped(to: display)
        let end = end.clamped(to: display)
        guard hypot(end.x - start.x, end.y - start.y) >= Self.minimumDrag else { return nil }

        let left = ((min(start.x, end.x) - display.minX) * scale).rounded()
        let right = ((max(start.x, end.x) - display.minX) * scale).rounded()
        let bottom = ((min(start.y, end.y) - display.minY) * scale).rounded()
        let top = ((max(start.y, end.y) - display.minY) * scale).rounded()
        guard right > left, top > bottom else { return nil }

        rect = CGRect(
            x: left / scale, y: bottom / scale,
            width: (right - left) / scale, height: (top - bottom) / scale
        )
        pixels = CGRect(
            x: left, y: (display.height * scale).rounded() - top,
            width: right - left, height: top - bottom
        )
    }
}

nonisolated extension CGPoint {
    func clamped(to rect: CGRect) -> CGPoint {
        CGPoint(
            x: min(max(x, rect.minX), rect.maxX),
            y: min(max(y, rect.minY), rect.maxY)
        )
    }
}
