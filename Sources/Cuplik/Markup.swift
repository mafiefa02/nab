import AppKit

/// Draws marks onto a picture, at the picture's full resolution.
enum Markup {
    private static let lineWidth: CGFloat = 3
    private static let edgeWidth: CGFloat = 1
    private static let arrowHead: CGFloat = 14
    private static let font = NSFont.systemFont(ofSize: 18, weight: .semibold)

    static func render(_ picture: Picture, marks: [Mark]) -> CGImage? {
        let image = picture.image
        guard !marks.isEmpty else { return image }
        guard let context = CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
            space: image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }
        context.scaleBy(x: picture.scale, y: picture.scale)
        draw(picture, marks: marks, in: context)
        return context.makeImage()
    }

    private static func draw(_ picture: Picture, marks: [Mark], in context: CGContext) {
        let bounds = CGRect(origin: .zero, size: picture.rect.size)
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: bounds)
        context.setShouldSmoothFonts(false)
        context.interpolationQuality = .none
        context.draw(picture.image, in: bounds)
        for mark in marks {
            switch mark {
            case .text(let string, let topLeft, let colour):
                drawText(string, topLeft: topLeft, colour, in: context)
            case .arrow(let start, let end, let colour):
                stroke(arrow(from: start, to: end), colour, in: context)
            case .box(let rect, let colour):
                stroke(CGPath(rect: rect, transform: nil), colour, in: context)
            case .blur(let rect):
                pixelate(rect.intersection(bounds), of: picture, in: context)
            }
        }
    }

    // MARK: Text

    static func attributes(_ colour: Colour) -> [NSAttributedString.Key: Any] {
        [.font: font, .foregroundColor: NSColor(cgColor: colour.cgColor) ?? .red]
    }

    static func textFrame(_ string: String, topLeft: CGPoint) -> CGRect {
        // An empty last line has no height of its own, so measure it with a stand-in.
        let measured = string.isEmpty || string.hasSuffix("\n") ? string + " " : string
        let size = NSAttributedString(string: measured, attributes: attributes(.red))
            .boundingRect(with: .infinite, options: .usesLineFragmentOrigin).size
        let (width, height) = (ceil(size.width), ceil(size.height))
        return CGRect(x: topLeft.x, y: topLeft.y - height, width: width, height: height)
    }

    private static func drawText(_ string: String, topLeft: CGPoint, _ colour: Colour, in context: CGContext) {
        let frame = textFrame(string, topLeft: topLeft)
        let edge: [NSAttributedString.Key: Any] = [
            .font: font,
            .strokeColor: NSColor(cgColor: colour.edge) ?? .white,
            .strokeWidth: 2 * edgeWidth / font.pointSize * 100,
        ]
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        context.setLineJoin(.round)
        for attributes in [edge, attributes(colour)] {
            NSAttributedString(string: string, attributes: attributes)
                .draw(with: frame, options: .usesLineFragmentOrigin)
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    // MARK: Lines

    private static func arrow(from start: CGPoint, to end: CGPoint) -> CGPath {
        let angle = atan2(end.y - start.y, end.x - start.x)
        let head = min(arrowHead, start.distance(to: end))
        func barb(_ turn: CGFloat) -> CGPoint {
            CGPoint(x: end.x - head * cos(angle + turn), y: end.y - head * sin(angle + turn))
        }
        let path = CGMutablePath()
        path.move(to: start)
        path.addLine(to: end)
        path.move(to: barb(0.5))
        path.addLine(to: end)
        path.addLine(to: barb(-0.5))
        return path
    }

    private static func stroke(_ path: CGPath, _ colour: Colour, in context: CGContext) {
        context.setLineCap(.round)
        context.setLineJoin(.round)
        for (color, width) in [(colour.edge, lineWidth + 2 * edgeWidth), (colour.cgColor, lineWidth)] {
            context.addPath(path)
            context.setStrokeColor(color)
            context.setLineWidth(width)
            context.strokePath()
        }
    }

    // MARK: Blur

    /// Replaces the area with a few flat blocks. Block size grows with the area,
    /// because small blocks over large lettering would still be readable.
    private static func pixelate(_ rect: CGRect, of picture: Picture, in context: CGContext) {
        let scale = picture.scale
        let pixels = CGRect(
            x: rect.minX * scale, y: CGFloat(picture.image.height) - rect.maxY * scale,
            width: rect.width * scale, height: rect.height * scale
        ).integral.intersection(CGRect(x: 0, y: 0, width: picture.image.width, height: picture.image.height))
        guard !pixels.isEmpty, let source = picture.image.cropping(to: pixels),
              let blocks = average(source, blockSide: blockSide(for: rect.size) * scale)
        else { return }

        context.saveGState()
        // Keeps clear window corners clear while hiding everything that is not.
        context.setBlendMode(.sourceAtop)
        context.interpolationQuality = .none
        context.setShouldAntialias(false)
        context.draw(blocks, in: CGRect(
            x: pixels.minX / scale, y: (CGFloat(picture.image.height) - pixels.maxY) / scale,
            width: pixels.width / scale, height: pixels.height / scale
        ))
        context.restoreGState()
    }

    static func blockSide(for size: CGSize) -> CGFloat {
        min(max(min(size.width, size.height) / 4, 16), 64)
    }

    /// One opaque pixel per block, each the mean of the pixels it replaces.
    private static func average(_ source: CGImage, blockSide: CGFloat) -> CGImage? {
        let space = source.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        let info = CGImageAlphaInfo.noneSkipLast.rawValue
        let (width, height) = (source.width, source.height)
        guard let full = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: space, bitmapInfo: info
        ) else { return nil }
        full.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))

        let columns = max(1, Int((CGFloat(width) / blockSide).rounded()))
        let rows = max(1, Int((CGFloat(height) / blockSide).rounded()))
        guard let small = CGContext(
            data: nil, width: columns, height: rows, bitsPerComponent: 8, bytesPerRow: columns * 4,
            space: space, bitmapInfo: info
        ), let input = full.data?.assumingMemoryBound(to: UInt8.self),
           let output = small.data?.assumingMemoryBound(to: UInt8.self)
        else { return nil }

        for row in 0..<rows {
            for column in 0..<columns {
                var sum = (0, 0, 0)
                let ys = row * height / rows..<(row + 1) * height / rows
                let xs = column * width / columns..<(column + 1) * width / columns
                for y in ys {
                    for x in xs {
                        let pixel = input + (y * width + x) * 4
                        sum = (sum.0 + Int(pixel[0]), sum.1 + Int(pixel[1]), sum.2 + Int(pixel[2]))
                    }
                }
                let count = max(1, ys.count * xs.count)
                let block = output + (row * columns + column) * 4
                (block[0], block[1], block[2], block[3]) =
                    (UInt8(sum.0 / count), UInt8(sum.1 / count), UInt8(sum.2 / count), 255)
            }
        }
        return small.makeImage()
    }
}

private extension CGSize {
    static let infinite = CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
}
