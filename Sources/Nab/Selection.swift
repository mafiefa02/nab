import CoreGraphics

/// An area on one display, snapped to that display's device pixels.
nonisolated struct Selection: Equatable {
    /// Points from the display's bottom-left corner, for drawing.
    let rect: CGRect
    /// Pixels from the still's top-left corner, for cropping.
    let pixels: CGRect

    /// Takes a global screen rect. Returns nil when no whole pixel of it is on the display.
    init?(_ area: CGRect, on display: CGRect, scale: CGFloat) {
        let area = area.intersection(display)
        guard !area.isNull else { return nil }
        pixels = Self.pixels(of: area, on: display, scale: scale)
        guard !pixels.isEmpty else { return nil }
        rect = CGRect(
            x: pixels.minX / scale, y: ((display.height * scale).rounded() - pixels.maxY) / scale,
            width: pixels.width / scale, height: pixels.height / scale
        )
    }

    /// Rounds each edge, not the size, so that neighbours always meet. May reach past the display.
    static func pixels(of area: CGRect, on display: CGRect, scale: CGFloat) -> CGRect {
        // Halves always go up. `rounded()` sends them away from zero, which is another way on the display to the left.
        func snapped(_ points: CGFloat) -> CGFloat { (points * scale + 0.5).rounded(.down) }
        let (left, right) = (snapped(area.minX - display.minX), snapped(area.maxX - display.minX))
        let (bottom, top) = (snapped(area.minY - display.minY), snapped(area.maxY - display.minY))
        return CGRect(
            x: left, y: (display.height * scale).rounded() - top, width: right - left, height: top - bottom
        )
    }

    /// Takes global screen points. Returns nil when the drag is too small to be meant.
    init?(from start: CGPoint, to end: CGPoint, on display: CGRect, scale: CGFloat) {
        let start = start.clamped(to: display)
        let end = end.clamped(to: display)
        guard start.distance(to: end) >= Press.minimumDrag else { return nil }
        self.init(CGRect(from: start, to: end), on: display, scale: scale)
    }
}
