import CoreGraphics

/// The image being edited and where it sits on its display.
struct Picture {
    /// The side of the square in which a window's round corner fits, in pixels.
    fileprivate static let cornerSide = 64

    let image: CGImage
    /// Points from the display's bottom-left corner.
    let rect: CGRect
    let display: FrozenDisplay

    var scale: CGFloat { display.scale }

    init(image: CGImage, rect: CGRect, display: FrozenDisplay) {
        self.image = image
        self.rect = rect
        self.display = display
    }

    /// How round the picture's clear corners are, in points. Zero when they are square.
    var cornerRadius: CGFloat {
        let side = min(Self.cornerSide, image.width, image.height)
        let (right, bottom) = (image.width - side, image.height - side)
        let radii = [(0, 0), (right, 0), (0, bottom), (right, bottom)].map { x, y -> CGFloat in
            guard let corner = image.cropping(to: CGRect(x: x, y: y, width: side, height: side)),
                  let context = CGContext(
                      data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ), let bytes = context.data?.assumingMemoryBound(to: UInt8.self)
            else { return 0 }
            context.draw(corner, in: CGRect(x: 0, y: 0, width: side, height: side))
            // Walk in along the diagonal until it is solid. A round corner starts (1 - 1/√2) of its radius in.
            var clear: CGFloat = 0
            for step in 0..<side {
                let alpha = bytes[((y == 0 ? step : side - 1 - step) * side + (x == 0 ? step : side - 1 - step)) * 4 + 3]
                clear += 1 - CGFloat(alpha) / 255
                if alpha == 255 { break }
            }
            return clear / (1 - 0.5.squareRoot())
        }
        return (radii.max() ?? 0) / scale
    }

    init?(cropping display: FrozenDisplay, to selection: Selection) {
        guard let image = display.image.cropping(to: selection.pixels) else { return nil }
        self.init(image: image, rect: selection.rect, display: display)
    }

    /// A window as it is in the still, without what is behind its round corners. `own` is a later picture of the window
    /// alone, and `whole` is where that is on the display, also past its edges, in pixels from the top left.
    /// Only the shape of `own` is used, never its colours, so that the result is one moment.
    ///
    /// Nil when the display shows too little of a corner to tell the window's colour there.
    init?(cropping display: FrozenDisplay, to selection: Selection, shapedBy own: CGImage, whole: CGRect) {
        let part = selection.pixels.offsetBy(dx: -whole.minX, dy: -whole.minY)
        guard let own = own.scaled(to: whole.size), let shape = WindowShape(own),
              let still = display.image.cropping(to: selection.pixels),
              let cut = Bitmap(still, in: part, width: shape.width, height: shape.height),
              shape.clearCorners(of: cut), let image = cut.image?.cropping(to: part)
        else { return nil }
        self.init(image: image, rect: selection.rect, display: display)
    }
}

/// The outline of a window, from a picture of it alone.
struct WindowShape {
    /// How many pixels deep the soft edge of a round corner can be, going in diagonally.
    private static let edge = 2

    private let own: Bitmap
    var width: Int { own.width }
    var height: Int { own.height }
    /// A large corner cannot reach past the middle.
    private var side: Int { min(Picture.cornerSide, width / 2, height / 2) }

    init?(_ image: CGImage) {
        guard let own = Bitmap(image) else { return nil }
        self.own = own
    }

    /// A corner square, walked from its tip towards the middle of the window.
    private struct Corner {
        let isRight, isBottom: Bool
        static let all = [(false, false), (true, false), (false, true), (true, true)].map(Corner.init)
    }

    private func offset(_ corner: Corner, _ x: Int, _ y: Int) -> Int {
        ((corner.isBottom ? height - 1 - y : y) * width + (corner.isRight ? width - 1 - x : x)) * 4
    }

    /// If not, the still shows what is behind the window too.
    var isSolidUpToRoundCorners: Bool {
        // Plain loops, because a closure for each of millions of pixels takes 150 ms.
        let (side, pixels) = (side, own.pixels)
        for y in 0..<height {
            let inset = min(y, height - 1 - y) < side ? side : 0
            for x in inset..<width - inset where pixels[(y * width + x) * 4 + 3] != 255 { return false }
        }
        return Corner.all.allSatisfy(isRound)
    }

    /// Whether what is missing from a corner is what rounding it takes away, and not a notch, a strip or a see-through part.
    private func isRound(_ corner: Corner) -> Bool {
        let side = side
        func alpha(_ x: Int, _ y: Int) -> UInt8 { own.pixels[offset(corner, x, y) + 3] }
        /// What is missing from each row.
        let cuts = (0..<side).map { y in (0..<side).first { alpha($0, y) == 255 } ?? side }
        let isSolidAfter = cuts.enumerated().allSatisfy { y, cut in (cut..<side).allSatisfy { alpha($0, y) == 255 } }
        guard isSolidAfter, let end = cuts.first, end > 0 else { return isSolidAfter && cuts.allSatisfy { $0 == 0 } }
        // It ends as far down as across, and between its ends stays below the straight line.
        return cuts.prefix(end - 1).allSatisfy { $0 > 0 }
            && cuts.enumerated().allSatisfy { $1 <= max(0, end - $0) }
            // A line around a square corner does not reach in this far.
            && cuts[end / 8] > end / 8
            // Only its edge is half clear.
            && cuts.enumerated().allSatisfy { y, cut in
                (0..<cut).allSatisfy { x in
                    alpha(x, y) == 0 || (1...Self.edge).contains { x + $0 < width && y + $0 < height && alpha(x + $0, y + $0) == 255 }
                }
            }
    }

    /// Takes away from a still of the same size what is outside the round corners. The soft edge of a corner has the
    /// background in it there, so it gets the colour of the solid pixel next to it. False when that one is not in the still.
    func clearCorners(of still: Bitmap) -> Bool {
        let side = side
        return Corner.all.allSatisfy { corner in
            (0..<side).allSatisfy { y in
                (0..<side).allSatisfy { x in
                    let pixel = offset(corner, x, y), alpha = own.pixels[pixel + 3]
                    // Not in the still when it is past the edge of the display.
                    guard alpha < 255, still.pixels[pixel + 3] == 255 else { return true }
                    var color = pixel
                    if alpha > 0 {
                        let solid = (1...Self.edge).lazy.filter { x + $0 < width && y + $0 < height }
                            .map { offset(corner, x + $0, y + $0) }
                            .first { own.pixels[$0 + 3] == 255 && still.pixels[$0 + 3] == 255 }
                        guard let solid else { return false }
                        color = solid
                    }
                    for channel in 0..<4 {
                        still.pixels[pixel + channel] = UInt8((Int(still.pixels[color + channel]) * Int(alpha) + 127) / 255)
                    }
                    return true
                }
            }
        }
    }
}

/// Pixels that can be read and changed: red, green, blue and alpha, from the top left.
final class Bitmap {
    let width, height: Int
    let pixels: UnsafeMutablePointer<UInt8>
    private let context: CGContext

    /// `image` at `part`, measured from the top left, and clear around it.
    init?(_ image: CGImage, in part: CGRect, width: Int, height: Int) {
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: image.colorSpace ?? CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let data = context.data else { return nil }
        context.draw(image, in: CGRect(x: part.minX, y: CGFloat(height) - part.maxY, width: part.width, height: part.height))
        pixels = data.assumingMemoryBound(to: UInt8.self)
        (self.context, self.width, self.height) = (context, width, height)
    }

    convenience init?(_ image: CGImage) {
        self.init(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height), width: image.width, height: image.height)
    }

    var image: CGImage? { context.makeImage() }
}

extension CGImage {
    /// For a display that is not as sharp as the one a window was drawn for.
    func scaled(to size: CGSize) -> CGImage? {
        if CGSize(width: width, height: height) == size { return self }
        return Bitmap(self, in: CGRect(origin: .zero, size: size), width: Int(size.width), height: Int(size.height))?.image
    }
}
