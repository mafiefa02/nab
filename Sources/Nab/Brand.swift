import AppKit

/// Nab's colours, type and icons. `docs/brand.md` says where each one belongs and where the brand stays out.
enum Brand {
    // MARK: Colour

    static let paper = colour(light: 0xF4FBF7, dark: 0x101A16)
    static let ink = colour(light: 0x0A1F18, dark: 0xECFAF3)
    static let quietInk = colour(light: 0x4F665D, dark: 0x9DB5AB)
    static let accent = colour(light: 0x0B6B49, dark: 0x6FDDAE)
    static let onAccent = colour(light: 0xFFFFFF, dark: 0x0A1F18)
    /// The lifted piece. Too pale for text.
    static let shine = colour(light: 0x62A512, dark: 0xB8F34A)
    /// The light of the capture overlay, from one corner to the other. The screen behind it is always dimmed, so these
    /// are the dark values of `shine` and `accent` in both appearances.
    static let lime = colour(light: 0xB8F34A, dark: 0xB8F34A)
    static let mint = colour(light: 0x6FDDAE, dark: 0x6FDDAE)

    // MARK: Type

    static let title = NSFont.systemFont(ofSize: 21, weight: .semibold)
    static let heading = NSFont.systemFont(ofSize: 17, weight: .semibold)
    static let body = NSFont.systemFont(ofSize: 13)

    // MARK: Icons

    static let menuBarIcon = menuBar(.piece, description: "Nab")
    static let menuBarCopied = menuBar(.tick, description: "Nab, copied")

    /// The mark in colour, for an empty state.
    static func mark(side: CGFloat) -> NSImage {
        image(side: side) { drawMark(.piece, screen: ink, lifted: shine) }
    }

    private enum Lifted { case piece, tick }

    private static func menuBar(_ lifted: Lifted, description: String) -> NSImage {
        let icon = image(side: grid) { drawMark(lifted, screen: .black, lifted: .black) }
        icon.isTemplate = true
        icon.accessibilityDescription = description
        return icon
    }

    private static let grid: CGFloat = 18

    private static func image(side: CGFloat, draw: @escaping () -> Void) -> NSImage {
        NSImage(size: CGSize(width: side, height: side), flipped: true) { _ in
            NSGraphicsContext.current?.cgContext.scaleBy(x: side / grid, y: side / grid)
            draw()
            return true
        }
    }

    /// The screen with a notch, and the piece that came out of it. Drawn on an 18 pt grid from the top left.
    private static func drawMark(_ lifted: Lifted, screen: NSColor, lifted colour: NSColor) {
        let rest = CGMutablePath()
        rest.move(to: CGPoint(x: 2, y: 10))
        for (corner, next, radius) in [
            (CGPoint(x: 2, y: 5), CGPoint(x: 8, y: 5), 2.0),
            (CGPoint(x: 8, y: 5), CGPoint(x: 8, y: 10), 1),
            (CGPoint(x: 8, y: 10), CGPoint(x: 13, y: 10), 1.4),
            (CGPoint(x: 13, y: 10), CGPoint(x: 13, y: 16), 1),
            (CGPoint(x: 13, y: 16), CGPoint(x: 2, y: 16), 2),
            (CGPoint(x: 2, y: 16), CGPoint(x: 2, y: 10), 2),
        ] {
            rest.addArc(tangent1End: corner, tangent2End: next, radius: radius)
        }
        rest.closeSubpath()
        screen.setFill()
        NSBezierPath(cgPath: rest).fill()

        switch lifted {
        case .piece:
            let piece = NSBezierPath(
                roundedRect: CGRect(x: -2.8, y: -2.8, width: 5.6, height: 5.6), xRadius: 1.5, yRadius: 1.5
            )
            piece.transform(using: AffineTransform(rotationByDegrees: 8))
            piece.transform(using: AffineTransform(translationByX: 12.87, byY: 5.13))
            colour.setFill()
            piece.fill()
        case .tick:
            let tick = NSBezierPath()
            tick.move(to: CGPoint(x: 10.6, y: 5))
            tick.line(to: CGPoint(x: 12.5, y: 7))
            tick.line(to: CGPoint(x: 15.4, y: 3.2))
            tick.lineWidth = 1.8
            tick.lineCapStyle = .round
            tick.lineJoinStyle = .round
            colour.setStroke()
            tick.stroke()
        }
    }

    private static func colour(light: Int, dark: Int) -> NSColor {
        NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(
                srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1
            )
        }
    }
}
