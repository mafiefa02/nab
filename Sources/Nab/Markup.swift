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
        let hidden = marks.compactMap { mark in
            if case .blur(let rect) = mark { pixels(under: rect, of: picture) } else { nil }
        }
        for mark in marks {
            switch mark {
            case .text(let string, let topLeft, let style):
                drawText(string, topLeft: topLeft, style, in: context)
            case .arrow(let start, let end, let style):
                stroke(arrow(from: start, to: end), style, in: context)
            case .box(let rect, let style):
                stroke(CGPath(rect: rect, transform: nil), style, in: context)
            case .blur(let rect):
                cover(pixels(under: rect, of: picture), hidden: hidden, of: picture, in: context)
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

    private static func drawText(_ string: String, topLeft: CGPoint, _ style: MarkStyle, in context: CGContext) {
        let frame = textFrame(string, topLeft: topLeft)
        let edge: [NSAttributedString.Key: Any] = [
            .font: font,
            .strokeColor: NSColor(cgColor: style.colour.edge) ?? .white,
            .strokeWidth: 2 * edgeWidth / font.pointSize * 100,
        ]
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        context.setLineJoin(.round)
        let letters = attributes(style.colour)
        for attributes in style.outlined ? [edge, letters] : [letters] {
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

    private static func stroke(_ path: CGPath, _ style: MarkStyle, in context: CGContext) {
        context.setLineCap(.round)
        context.setLineJoin(.round)
        let edge = (style.colour.edge, lineWidth + 2 * edgeWidth), line = (style.colour.cgColor, lineWidth)
        for (color, width) in style.outlined ? [edge, line] : [line] {
            context.addPath(path)
            context.setStrokeColor(color)
            context.setLineWidth(width)
            context.strokePath()
        }
    }

    // MARK: Blur

    /// Every pixel the area touches, even partly, counted from the picture's top-left corner.
    private static func pixels(under rect: CGRect, of picture: Picture) -> CGRect {
        let (scale, image) = (picture.scale, picture.image)
        let area = CGRect(
            x: rect.minX * scale, y: CGFloat(image.height) - rect.maxY * scale,
            width: rect.width * scale, height: rect.height * scale
        )
        return area.integral.intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
    }

    /// Paints solid blocks over the area. Nothing about them comes from the pixels
    /// they cover: averages of hidden text are enough to work out what it said.
    private static func cover(_ area: CGRect, hidden: [CGRect], of picture: Picture, in context: CGContext) {
        guard !area.isEmpty else { return }
        let space = picture.image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        let base = colour(around: area, avoiding: hidden, in: picture, space)
        let side = blockSide(for: CGSize(width: area.width / picture.scale, height: area.height / picture.scale)) * picture.scale
        let columns = max(1, Int((area.width / side).rounded())), rows = max(1, Int((area.height / side).rounded()))
        // Seeded by the top-left corner, so the pattern holds still while the area is dragged out.
        let seed = UInt64(area.minX) << 32 | UInt64(area.minY)

        context.saveGState()
        defer { context.restoreGState() }
        context.scaleBy(x: 1 / picture.scale, y: 1 / picture.scale)
        context.setShouldAntialias(false)
        for row in 0..<rows {
            for column in 0..<columns {
                let shade = CGFloat(random(seed, row, column) % 7) / 3 - 1
                let color = base.map { min(max($0 + shade * shadeRange, 0), 1) }
                guard let fill = CGColor(colorSpace: space, components: color + [1]) else { continue }
                let (left, right) = (column * Int(area.width) / columns, (column + 1) * Int(area.width) / columns)
                let (top, bottom) = (row * Int(area.height) / rows, (row + 1) * Int(area.height) / rows)
                context.setFillColor(fill)
                context.fill(CGRect(
                    x: Int(area.minX) + left, y: picture.image.height - Int(area.minY) - bottom,
                    width: right - left, height: bottom - top
                ))
            }
        }
    }

    private static let shadeRange: CGFloat = 0.05

    /// The mean of the visible pixels just outside the area, or grey when there are none.
    /// Pixels under any other blur do not count, or two blurs would reveal each other.
    private static func colour(
        around area: CGRect, avoiding hidden: [CGRect], in picture: Picture, _ space: CGColorSpace
    ) -> [CGFloat] {
        let width = 2 * picture.scale
        let frame = CGRect(x: 0, y: 0, width: picture.image.width, height: picture.image.height)
        let strips = [
            CGRect(x: area.minX - width, y: area.minY - width, width: area.width + 2 * width, height: width),
            CGRect(x: area.minX - width, y: area.maxY, width: area.width + 2 * width, height: width),
            CGRect(x: area.minX - width, y: area.minY, width: width, height: area.height),
            CGRect(x: area.maxX, y: area.minY, width: width, height: area.height),
        ]
        var sum = (red: 0, green: 0, blue: 0, alpha: 0)
        for strip in strips.map({ $0.intersection(frame) }) where !strip.isEmpty {
            guard let source = picture.image.cropping(to: strip), let context = CGContext(
                data: nil, width: source.width, height: source.height, bitsPerComponent: 8,
                bytesPerRow: source.width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ), let bytes = context.data?.assumingMemoryBound(to: UInt8.self) else { continue }
            context.draw(source, in: CGRect(x: 0, y: 0, width: source.width, height: source.height))
            let near = hidden.filter { $0.intersects(strip) }
            for y in 0..<source.height {
                for x in 0..<source.width {
                    let point = CGPoint(x: strip.minX + CGFloat(x), y: strip.minY + CGFloat(y))
                    if near.contains(where: { $0.contains(point) }) { continue }
                    let pixel = bytes + (y * source.width + x) * 4
                    sum.red += Int(pixel[0])
                    sum.green += Int(pixel[1])
                    sum.blue += Int(pixel[2])
                    sum.alpha += Int(pixel[3])
                }
            }
        }
        guard sum.alpha > 0 else { return [0.5, 0.5, 0.5] }
        return [sum.red, sum.green, sum.blue].map { CGFloat($0) / CGFloat(sum.alpha) }
    }

    /// The same number for the same block every time (SplitMix64).
    private static func random(_ seed: UInt64, _ row: Int, _ column: Int) -> UInt64 {
        var z = seed &+ (UInt64(row) << 16 | UInt64(column) &+ 1) &* 0x9E37_79B9_7F4A_7C15
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Grows with the area, only so that a large one does not look busy.
    static func blockSide(for size: CGSize) -> CGFloat {
        min(max(min(size.width, size.height) / 4, 16), 64)
    }
}

private extension CGSize {
    static let infinite = CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
}
