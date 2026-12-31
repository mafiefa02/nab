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
}
