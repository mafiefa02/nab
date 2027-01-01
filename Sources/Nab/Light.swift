import AppKit
import SwiftUI

/// What the light is around. The caller says, because the shape alone does not tell.
nonisolated enum Subject {
    /// The window under the pointer. Without one, the edge of the display is lit instead.
    case window
    case area
    /// What the editor works on. It draws the picture itself, and nothing beside it may have a colour.
    case picture
}

/// The lines and the glow around a target, in points from the target outwards.
nonisolated struct LightStyle: Hashable {
    /// Between the target and the ring, so that a white window does not run into it.
    static let keyline: CGFloat = 1

    var ring: CGFloat
    /// How solid the coloured ring is.
    var solidity: CGFloat = 1
    /// How far the glow goes before it starts to fade, how soft it is, and how strong.
    var band: CGFloat = 0
    var blur: CGFloat = 0
    var strength: CGFloat = 0
    /// A second dark line, outside the ring.
    var outline: CGFloat = 0

    static let window = LightStyle(ring: 2, solidity: 0.85, band: 8, blur: 8, strength: 0.55)
    static let area = LightStyle(ring: 2, solidity: 0.85, band: 4, blur: 5, strength: 0.45)
    /// While it closes in, the light around a window is stronger than where it comes to rest.
    static let entering = LightStyle(ring: 3, band: 10, blur: 12, strength: 0.9)
    static let picture = LightStyle(ring: 2)
    static let contrast = LightStyle(ring: 4, outline: 1)
    /// On the edge of the display itself. Its glow goes inwards.
    static let display = LightStyle(ring: 3, band: 8, blur: 16, strength: 1)

    static func of(_ subject: Subject, increasesContrast: Bool) -> LightStyle {
        if increasesContrast { return .contrast }
        return switch subject {
        case .window: .window
        case .area: .area
        case .picture: .picture
        }
    }

    /// How far the lines go.
    var reach: CGFloat { Self.keyline + ring + outline }
    /// How far the glow goes. The same for both lights around a window, so that one can turn into the other.
    var spread: CGFloat { self == .window ? Self.entering.spread : band + blur }
}

nonisolated struct Sides: OptionSet, Hashable {
    let rawValue: Int
    static let left = Sides(rawValue: 1), right = Sides(rawValue: 2), bottom = Sides(rawValue: 4), top = Sides(rawValue: 8)
    static let all: Sides = [.left, .right, .bottom, .top]
}

/// Where the lines go: around the target, but never off the displays.
nonisolated struct LightPlace: Equatable {
    /// The lines are outside this.
    private(set) var hole: CGRect
    /// The sides that had to move into the target. Their glow goes inwards too.
    private(set) var inward: Sides = []

    /// All in global points. A side that another display goes on from stays where it is, or a window across both
    /// would get a line along the join.
    init(around target: CGRect, on display: CGRect, beside others: [CGRect], reach: CGFloat) {
        let part = target.intersection(display)
        var (left, right, bottom, top) = (target.minX, target.maxX, target.minY, target.maxY)
        func isOuter(_ strip: CGRect) -> Bool { !others.contains { $0.intersects(strip) } }
        // Something too narrow would be left with less than nothing.
        if part.width >= 2 * reach {
            if left < display.minX + reach, isOuter(CGRect(x: display.minX - 1, y: part.minY, width: 1, height: part.height)) {
                left = display.minX + reach
                inward.insert(.left)
            }
            if right > display.maxX - reach, isOuter(CGRect(x: display.maxX, y: part.minY, width: 1, height: part.height)) {
                right = display.maxX - reach
                inward.insert(.right)
            }
        }
        if part.height >= 2 * reach {
            if bottom < display.minY + reach, isOuter(CGRect(x: part.minX, y: display.minY - 1, width: part.width, height: 1)) {
                bottom = display.minY + reach
                inward.insert(.bottom)
            }
            if top > display.maxY - reach, isOuter(CGRect(x: part.minX, y: display.maxY, width: part.width, height: 1)) {
                top = display.maxY - reach
                inward.insert(.top)
            }
        }
        hole = CGRect(x: left, y: bottom, width: right - left, height: top - bottom)
    }
}

/// A ring and its glow as a small picture that stretches around a target of any size. It only says how solid the light is.
/// The colours are not in it, because a stretched gradient would be one flat colour along each side.
struct LightMask {
    let image: CGImage
    /// How far it reaches outside the target.
    let margin: CGFloat
    /// The part that stretches, as `CALayer.contentsCenter` wants it.
    let center: CGRect

    private struct Key: Hashable {
        let style: LightStyle, radius: CGFloat, inward: Sides, scale: CGFloat
    }
    private static var made: [Key: LightMask] = [:]

    /// A round corner of macOS starts this many radii before the tip.
    private nonisolated static let cornerLength: CGFloat = 1.53

    /// The radius to draw, so that two corners fit along the shorter side.
    nonisolated static func radius(_ radius: CGFloat, fitting size: CGSize) -> CGFloat {
        let most = min(size.width, size.height) / (2 * cornerLength)
        return min((radius * 2).rounded(), (most * 2).rounded(.down)) / 2
    }

    /// Draws what the first capture needs, which takes longer than a frame.
    static func warmUp() {
        for scale in Set(NSScreen.screens.map(\.backingScaleFactor)) {
            _ = mask(.display, scale: scale)
            _ = mask(.area, scale: scale)
            for inward in [[], Sides.all] { _ = mask(.window, inward: inward, scale: scale) }
            for style in [LightStyle.window, .entering] { _ = mask(style, radius: Picker.usualRadius, scale: scale) }
        }
    }

    static func mask(_ style: LightStyle, radius: CGFloat = 0, inward: Sides = [], scale: CGFloat) -> LightMask? {
        let key = Key(style: style, radius: radius, inward: inward, scale: scale)
        if let mask = made[key] { return mask }
        let mask = LightMask(style, radius: radius, inward: inward, scale: scale)
        made[key] = mask
        return mask
    }

    private init?(_ style: LightStyle, radius: CGFloat, inward: Sides, scale: CGFloat) {
        // The light on the edge of the display has no target. Its ring is the outermost thing there is.
        let isDisplay = style == .display
        margin = isDisplay ? 0 : max(style.spread, style.reach)
        let bend = (radius * Self.cornerLength * scale).rounded(.down) / scale
        let cap = margin + max(bend, isDisplay || !inward.isEmpty ? style.spread : 0)
        let pixels = Int(2 * cap * scale) + 1
        guard let context = CGContext(
            data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.scaleBy(x: scale, y: scale)
        let whole = CGRect(x: 0, y: 0, width: CGFloat(pixels) / scale, height: CGFloat(pixels) / scale)
        let hole = whole.insetBy(dx: margin, dy: margin)
        func shape(_ outset: CGFloat) -> CGPath {
            let rect = hole.insetBy(dx: -outset, dy: -outset)
            guard radius > 0 else { return CGPath(rect: rect, transform: nil) }
            return RoundedRectangle(cornerRadius: radius + outset, style: .continuous).path(in: rect).cgPath
        }
        /// The soft shadow of a path, without the path itself, which is drawn out of sight.
        func glow(_ path: CGPath) {
            let away = 4 * whole.width
            context.setShadow(
                offset: CGSize(width: away * scale, height: 0), blur: style.blur * scale,
                color: CGColor(gray: 1, alpha: style.strength)
            )
            context.translateBy(x: -away, y: 0)
            context.addPath(path)
            context.setFillColor(.white)
            context.fillPath(using: .evenOdd)
        }

        if style.strength > 0, !isDisplay {
            context.saveGState()
            context.addRect(whole)
            context.addPath(shape(LightStyle.keyline))
            context.clip(using: .evenOdd)
            glow(shape(style.band))
            context.restoreGState()
        }
        let lit = isDisplay ? Sides.all : inward
        if style.strength > 0, !lit.isEmpty {
            // Walls around the hole, which throw their light into it. Measured from the edge of the display.
            let depth = isDisplay ? style.band : style.band - style.reach
            let walls = CGMutablePath(), far = whole.insetBy(dx: -whole.width, dy: -whole.height)
            var inside = far
            if lit.contains(.left) { inside = inside.divided(atDistance: hole.minX + depth - inside.minX, from: .minXEdge).remainder }
            if lit.contains(.right) { inside = inside.divided(atDistance: inside.maxX - hole.maxX + depth, from: .maxXEdge).remainder }
            if lit.contains(.bottom) { inside = inside.divided(atDistance: hole.minY + depth - inside.minY, from: .minYEdge).remainder }
            if lit.contains(.top) { inside = inside.divided(atDistance: inside.maxY - hole.maxY + depth, from: .maxYEdge).remainder }
            walls.addRect(far)
            walls.addRect(inside)
            context.saveGState()
            context.addPath(shape(0))
            context.clip()
            glow(walls)
            context.restoreGState()
        }
        let inner = isDisplay ? -style.ring : LightStyle.keyline
        context.addPath(shape(inner + style.ring))
        context.addPath(shape(inner))
        context.setBlendMode(.copy)
        context.setFillColor(CGColor(gray: 1, alpha: style.solidity))
        context.fillPath(using: .evenOdd)

        guard let image = context.makeImage() else { return nil }
        self.image = image
        let one = 1 / CGFloat(pixels)
        center = CGRect(x: cap * scale * one, y: cap * scale * one, width: one, height: one)
    }
}

/// What the user asked of every app in the settings of macOS.
struct Comfort {
    let reducesMotion, increasesContrast: Bool

    /// The arguments are for `verify-nab`, which must not touch the settings of the Mac.
    static var current: Comfort {
        let (workspace, arguments) = (NSWorkspace.shared, CommandLine.arguments)
        return Comfort(
            reducesMotion: workspace.accessibilityDisplayShouldReduceMotion || arguments.contains("--reduce-motion"),
            increasesContrast: workspace.accessibilityDisplayShouldIncreaseContrast || arguments.contains("--increase-contrast")
        )
    }
}
