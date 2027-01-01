import CoreGraphics

/// The image being edited and where it sits on its display.
struct Picture {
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
        let side = min(64, image.width, image.height)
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

    /// The still's picture of a window that nothing covers, with the clear corners of the window's own picture.
    /// Where the window is see-through its own pixels stay, because the still also shows what is behind it.
    init?(cropping display: FrozenDisplay, to selection: Selection, shapedBy window: CGImage) {
        let (width, height) = (window.width, window.height)
        guard let still = display.image.cropping(to: selection.pixels), still.width == width, still.height == height
        else { return nil }
        func pixels(of image: CGImage) -> (CGContext, UnsafeMutablePointer<UInt32>)? {
            guard let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: still.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
            ), let data = context.data else { return nil }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return (context, data.assumingMemoryBound(to: UInt32.self))
        }
        guard let (context, shaped) = pixels(of: window), let (stillContext, shown) = pixels(of: still) else { return nil }
        withExtendedLifetime(stillContext) {
            let solid = UInt32(bigEndian: 0xFF)
            for index in 0..<width * height where shaped[index] & solid == solid { shaped[index] = shown[index] }
        }
        guard let image = context.makeImage() else { return nil }
        self.init(image: image, rect: selection.rect, display: display)
    }
}
