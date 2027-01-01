import CoreGraphics

/// The image being edited and where it sits on its display.
struct Picture {
    /// The side of the square in which a window's round corner fits, in pixels.
    private static let cornerSide = 64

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
    /// alone. Only its shape is used, never its colours, so that the result is one moment.
    ///
    /// Nil when that shape is not solid up to round corners. The still then also shows what is behind the window.
    init?(cropping display: FrozenDisplay, to selection: Selection, shapedBy own: CGImage) {
        let (width, height) = (own.width, own.height)
        guard let still = display.image.cropping(to: selection.pixels), still.width == width, still.height == height
        else { return nil }
        func drawn(_ image: CGImage) -> (CGContext, UnsafeMutablePointer<UInt8>)? {
            // Also for the shape. Core Graphics gets the last pixel of an alpha-only context wrong.
            guard let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: still.colorSpace ?? CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ), let data = context.data else { return nil }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return (context, data.assumingMemoryBound(to: UInt8.self))
        }
        guard let (shape, shapePixels) = drawn(own), let (context, pixels) = drawn(still) else { return nil }
        // A round corner never reaches past the straight line between its two ends.
        let corner = min(Self.cornerSide, width / 2, height / 2)
        let isCut = withExtendedLifetime(shape) {
            (0..<height).allSatisfy { row in
                let start = row * width * 4, pixels = pixels + start
                func alpha(_ column: Int) -> UInt8 { shapePixels[start + column * 4 + 3] }
                guard let first = (0..<width).first(where: { alpha($0) == 255 }),
                      let last = (first..<width).last(where: { alpha($0) == 255 })
                else { return false }
                let widest = max(0, corner - min(row, height - 1 - row))
                guard max(first, width - 1 - last) <= widest, (first...last).allSatisfy({ alpha($0) == 255 }) else { return false }
                // The edge of a corner is half clear, and the still has the background in it. The pixel beside it has not.
                for (edge, solid) in [(0..<first, first), (last + 1..<width, last)] {
                    for column in edge {
                        for channel in 0..<4 {
                            pixels[column * 4 + channel] = UInt8((Int(pixels[solid * 4 + channel]) * Int(alpha(column)) + 127) / 255)
                        }
                    }
                }
                return true
            }
        }
        guard isCut, let image = context.makeImage() else { return nil }
        self.init(image: image, rect: selection.rect, display: display)
    }
}
