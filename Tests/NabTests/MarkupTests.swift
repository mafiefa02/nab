import AppKit
import Testing
@testable import Nab

private typealias Picture = Nab.Picture // AppKit has an old type of the same name

@MainActor struct MarkupTests {
    /// Fine black and white stripes, the worst case for hiding detail.
    private func picture(scale: CGFloat, width: CGFloat = 200, height: CGFloat = 100) throws -> Picture {
        let context = try #require(bitmap(Int(width * scale), Int(height * scale)))
        for x in 0..<context.width {
            context.setFillColor(gray: x % 4 < 2 ? 0 : 1, alpha: 1)
            context.fill(CGRect(x: x, y: 0, width: 1, height: context.height))
        }
        let image = try #require(context.makeImage())
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        let display = FrozenDisplay(frame: rect, visibleFrame: rect, scale: scale, image: image)
        return Picture(image: image, rect: rect, display: display)
    }

    private func bitmap(_ width: Int, _ height: Int) -> CGContext? {
        CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
    }

    /// Red values of one row, counted from the top.
    private func row(_ y: Int, of image: CGImage) throws -> [UInt8] {
        let context = try #require(bitmap(image.width, image.height))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        return (0..<image.width).map { bytes[(y * image.width + $0) * 4] }
    }

    @Test(arguments: [1, 2] as [CGFloat], [false, true])
    func exportKeepsEveryPixelOutsideTheMarks(scale: CGFloat, outlined: Bool) throws {
        let picture = try picture(scale: scale)
        let marks: [Mark] = [
            .text("Hi", topLeft: CGPoint(x: 10, y: 95), MarkStyle(colour: .red, outlined: outlined)),
            .arrow(from: CGPoint(x: 20, y: 50), to: CGPoint(x: 90, y: 60), MarkStyle(colour: .white, outlined: outlined)),
            .box(CGRect(x: 100, y: 40, width: 60, height: 40), MarkStyle(colour: .black, outlined: outlined)),
            .blur(CGRect(x: 100, y: 40, width: 60, height: 40)),
        ]
        let image = try #require(Markup.render(picture, marks: marks))
        #expect(image.width == Int(200 * scale))
        #expect(image.height == Int(100 * scale))
        let bottom = Int(95 * scale)
        #expect(try row(bottom, of: image) == row(bottom, of: picture.image))
    }

    /// A flat grey picture with `secret` painted into one area.
    private func picture(hiding area: CGRect, scale: CGFloat, secret: (CGContext) -> Void) throws -> Picture {
        let size = CGSize(width: 200, height: 100)
        let context = try #require(bitmap(Int(size.width * scale), Int(size.height * scale)))
        context.setFillColor(gray: 0.6, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
        context.clip(to: CGRect(
            x: area.minX * scale, y: area.minY * scale, width: area.width * scale, height: area.height * scale
        ).integral)
        secret(context)
        let image = try #require(context.makeImage())
        let rect = CGRect(origin: .zero, size: size)
        return Picture(image: image, rect: rect, display: FrozenDisplay(frame: rect, visibleFrame: rect, scale: scale, image: image))
    }

    private func bytes(_ image: CGImage) throws -> [UInt8] {
        let context = try #require(bitmap(image.width, image.height))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let data = try #require(context.data)
        return Array(UnsafeRawBufferPointer(start: data, count: image.width * image.height * 4))
    }

    /// Red, green and blue of every pixel in `area`, which counts points from the bottom left.
    private func colours(in area: CGRect, of image: CGImage, scale: CGFloat) throws -> [[Int]] {
        let part = try #require(image.cropping(to: CGRect(
            x: area.minX * scale, y: CGFloat(image.height) - area.maxY * scale, width: area.width * scale, height: area.height * scale
        )))
        let all = try bytes(part)
        return stride(from: 0, to: all.count, by: 4).map { start in (0..<3).map { Int(all[start + $0]) } }
    }

    @Test(arguments: [1, 2] as [CGFloat], [Tool.text, .arrow, .box])
    func marksHaveAnOutlineOnlyWhenAsked(scale: CGFloat, tool: Tool) throws {
        // The grey under the marks is 153 in every channel, and the red of a mark is 255, 69, 59.
        let grey = try picture(hiding: .zero, scale: scale, secret: { _ in })
        for outlined in [false, true] {
            let style = MarkStyle(colour: .red, outlined: outlined), mark: Mark, area: CGRect
            switch tool {
            case .text: (mark, area) = (.text("Hill", topLeft: CGPoint(x: 40, y: 60), style), CGRect(x: 40, y: 36, width: 60, height: 24))
            case .arrow: (mark, area) = (.arrow(from: CGPoint(x: 40, y: 50), to: CGPoint(x: 120, y: 50), style), CGRect(x: 35, y: 35, width: 90, height: 30))
            case .box, .blur: (mark, area) = (.box(CGRect(x: 40, y: 30, width: 70, height: 40), style), CGRect(x: 35, y: 25, width: 80, height: 50))
            }
            let pixels = try colours(in: area, of: #require(Markup.render(grey, marks: [mark])), scale: scale)
            let red = pixels.count { zip($0, [255, 69, 59]).allSatisfy { abs($0 - $1) <= 3 } }
            let greenest = try #require(pixels.map { $0[1] }.max())
            #expect(red > 20, "it is drawn in its own colour")
            #expect(outlined ? greenest > 200 : greenest <= 155, "outlined: \(outlined), greenest: \(greenest)")
        }
    }

    /// `mark` drawn by hand: a line of 3 pt, and 1 pt of edge around it when outlined. Every number is written
    /// out here, so a change in Markup shows. Outlined marks looked exactly like this before the outline was a choice.
    private func expected(_ tool: Tool, _ style: MarkStyle, on picture: Picture) throws -> CGImage {
        let (line, edge): (CGColor, CGColor) = switch style.colour {
        case .red: (CGColor(srgbRed: 1, green: 0.27, blue: 0.23, alpha: 1), CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.9))
        case .yellow: (CGColor(srgbRed: 1, green: 0.84, blue: 0.04, alpha: 1), CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.7))
        case .white: (CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1), CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.7))
        case .black: (CGColor(srgbRed: 0.11, green: 0.11, blue: 0.12, alpha: 1), CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.9))
        }
        // The same pixel layout as the copy, or rounding would differ.
        let space = try #require(picture.image.colorSpace)
        let context = try #require(CGContext(
            data: nil, width: picture.image.width, height: picture.image.height, bitsPerComponent: 8, bytesPerRow: 0,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ))
        context.scaleBy(x: picture.scale, y: picture.scale)
        context.draw(picture.image, in: picture.rect)
        context.setShouldSmoothFonts(false)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        if tool == .text {
            let font = NSFont.systemFont(ofSize: 18, weight: .semibold)
            let letters: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: try #require(NSColor(cgColor: line))]
            // In percent of the font size. Half of these 2 pt falls inside the letter, which is drawn over it.
            let around: [NSAttributedString.Key: Any] = [
                .font: font, .strokeColor: try #require(NSColor(cgColor: edge)), .strokeWidth: 2 / 18.0 * 100,
            ]
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            for attributes in style.outlined ? [around, letters] : [letters] {
                NSAttributedString(string: Self.string, attributes: attributes)
                    .draw(with: Markup.textFrame(Self.string, topLeft: Self.topLeft), options: .usesLineFragmentOrigin)
            }
        } else {
            let path = CGMutablePath()
            if tool == .box {
                path.addRect(Self.box)
            } else {
                let angle = atan2(Self.end.y - Self.start.y, Self.end.x - Self.start.x)
                let barbs = [0.5, -0.5].map { CGPoint(x: Self.end.x - 14 * cos(angle + $0), y: Self.end.y - 14 * sin(angle + $0)) }
                path.addLines(between: [Self.start, Self.end])
                path.addLines(between: [barbs[0], Self.end, barbs[1]])
            }
            let strokes: [(CGColor, CGFloat)] = style.outlined ? [(edge, 5), (line, 3)] : [(line, 3)]
            for (colour, width) in strokes {
                context.addPath(path)
                context.setStrokeColor(colour)
                context.setLineWidth(width)
                context.strokePath()
            }
        }
        return try #require(context.makeImage())
    }

    private static let string = "Hi café\nyou", topLeft = CGPoint(x: 40, y: 80)
    private static let box = CGRect(x: 40, y: 30, width: 70, height: 40)
    private static let start = CGPoint(x: 30, y: 25), end = CGPoint(x: 150, y: 70)

    @Test(arguments: Colour.allCases, [Tool.text, .arrow, .box])
    func everyPixelOfAMarkIsAsExpected(colour: Colour, tool: Tool) throws {
        for (scale, outlined) in [(1, false), (1, true), (2, false), (2, true)] as [(CGFloat, Bool)] {
            let style = MarkStyle(colour: colour, outlined: outlined), grey = try picture(hiding: .zero, scale: scale, secret: { _ in })
            let mark: Mark = switch tool {
            case .text: .text(Self.string, topLeft: Self.topLeft, style)
            case .arrow: .arrow(from: Self.start, to: Self.end, style)
            case .box, .blur: .box(Self.box, style)
            }
            let drawn = try bytes(#require(Markup.render(grey, marks: [mark]))), wanted = try bytes(expected(tool, style, on: grey))
            let wrong = zip(drawn, wanted).count { $0 != $1 }
            #expect(wrong == 0, "\(scale)x, outlined: \(outlined)")
        }
    }

    @Test func outlinedAndPlainMarksShareAPicture() throws {
        let grey = try picture(hiding: .zero, scale: 2, secret: { _ in })
        let left = CGRect(x: 0, y: 0, width: 100, height: 100), right = CGRect(x: 100, y: 0, width: 100, height: 100)
        let outlined = Mark.box(CGRect(x: 20, y: 20, width: 60, height: 60), MarkStyle(colour: .red, outlined: true))
        let plain = Mark.box(CGRect(x: 120, y: 20, width: 60, height: 60), MarkStyle(colour: .red))
        func half(_ area: CGRect, _ marks: [Mark]) throws -> [[Int]] {
            try colours(in: area, of: #require(Markup.render(grey, marks: marks)), scale: 2)
        }
        for both in [[outlined, plain], [plain, outlined]] {
            #expect(try half(left, both) == half(left, [outlined]))
            #expect(try half(right, both) == half(right, [plain]))
        }
        #expect(try half(left, [outlined]) != half(right, [plain]))
    }

    /// Dark, light and see-through content that must all look the same once blurred.
    private let secrets: [(CGContext) -> Void] = [
        { _ in },
        { $0.setFillColor(gray: 0, alpha: 1); $0.fill(CGRect(x: 0, y: 0, width: 230, height: 400)) },
        { $0.clear(CGRect(x: 0, y: 0, width: 190, height: 90)) },
    ]

    @Test(arguments: [1, 2] as [CGFloat])
    func blurDoesNotDependOnWhatItHides(scale: CGFloat) throws {
        for area in [
            CGRect(x: 40, y: 20, width: 96, height: 60), CGRect(x: 40.3, y: 20.7, width: 95.9, height: 59.2),
            CGRect(x: 0, y: 0, width: 200, height: 100), CGRect(x: -10, y: 60, width: 60, height: 80),
        ] {
            let copies = try secrets.map {
                try bytes(#require(Markup.render(picture(hiding: area, scale: scale, secret: $0), marks: [.blur(area)])))
            }
            #expect(copies[1] == copies[0])
            #expect(copies[2] == copies[0])
        }
    }

    @Test func overlappingAndTouchingBlursDoNotLeakIntoEachOther() throws {
        let hidden = CGRect(x: 60, y: 20, width: 60, height: 60)
        for other in [CGRect(x: 100, y: 30, width: 60, height: 40), CGRect(x: 120, y: 20, width: 40, height: 60)] {
            for marks in [[Mark.blur(hidden), .blur(other)], [.blur(other), .blur(hidden)]] {
                let copies = try secrets.map {
                    try bytes(#require(Markup.render(picture(hiding: hidden, scale: 2, secret: $0), marks: marks)))
                }
                #expect(copies[1] == copies[0])
                #expect(copies[2] == copies[0])
            }
        }
    }

    @Test func blurIsSolidOverClearCorners() throws {
        let area = CGRect(x: 0, y: 0, width: 200, height: 100)
        let image = try #require(Markup.render(picture(hiding: area, scale: 1, secret: secrets[2]), marks: [.blur(area)]))
        let pixels = try bytes(image)
        #expect(stride(from: 3, to: pixels.count, by: 4).allSatisfy { pixels[$0] == 255 })
    }

    @Test func aTextUnderABlurLeavesNoShapeInTheAlpha() throws {
        let clear = CGRect(x: 0, y: 0, width: 200, height: 100)
        let picture = try picture(hiding: clear, scale: 2, secret: { $0.clear(CGRect(x: 0, y: 0, width: 400, height: 200)) })
        let area = CGRect(x: 20, y: 20, width: 120, height: 60)
        let blur = Mark.blur(area), text = Mark.text("Secret", topLeft: CGPoint(x: 40, y: 60), MarkStyle(colour: .red))
        let with = try bytes(#require(Markup.render(picture, marks: [text, blur])))
        #expect(try with == bytes(#require(Markup.render(picture, marks: [blur]))))
    }

    @Test func blurTakesItsColourFromAround() throws {
        let area = CGRect(x: 40, y: 20, width: 96, height: 60)
        let image = try #require(Markup.render(picture(hiding: area, scale: 1, secret: secrets[1]), marks: [.blur(area)]))
        let inside = try row(50, of: image)[40..<136].map(Int.init)
        #expect(inside.allSatisfy { abs($0 - 153) <= 14 })
        #expect(Set(inside).count > 1)
    }

    @Test func blurBlocksGrowWithTheArea() {
        #expect(Markup.blockSide(for: CGSize(width: 300, height: 20)) == 16)
        #expect(Markup.blockSide(for: CGSize(width: 300, height: 120)) == 30)
        #expect(Markup.blockSide(for: CGSize(width: 1440, height: 900)) == 64)
    }

    @Test(arguments: [0, 10, 16, 26] as [CGFloat])
    func cornerRadiusIsReadFromTheClearCorners(radius: CGFloat) throws {
        let size = CGRect(x: 0, y: 0, width: 200, height: 100), context = try #require(bitmap(400, 200))
        context.scaleBy(x: 2, y: 2)
        context.addPath(CGPath(roundedRect: size, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.fillPath()
        let image = try #require(context.makeImage())
        let display = FrozenDisplay(frame: size, visibleFrame: size, scale: 2, image: image)
        #expect(abs(Picture(image: image, rect: size, display: display).cornerRadius - radius) < 1)
    }

    @Test func undoAndRedo() {
        let first = Mark.blur(CGRect(x: 0, y: 0, width: 10, height: 10))
        let second = Mark.box(CGRect(x: 0, y: 0, width: 10, height: 10), MarkStyle(colour: .red))
        var history = History()
        history.commit([first])
        history.commit([first, second])
        history.commit([first, second])
        history.undo()
        #expect(history.marks == [first])
        history.undo()
        history.undo()
        #expect(history.marks.isEmpty)
        history.redo()
        #expect(history.marks == [first])
        history.commit([second])
        history.redo()
        #expect(history.marks == [second])
    }
}

@MainActor struct ToolbarTests {
    @Test func theOutlineButtonSaysWhetherItIsOn() throws {
        let toolbar = Toolbar(scale: 2, onTool: { _ in }, onColour: {}, onOutline: {}, onCopy: {})
        let button = try #require(toolbar.subviews.first { $0.accessibilityLabel() == "Outline" })
        for outlined in [true, false] {
            toolbar.show(.box, MarkStyle(colour: .red, outlined: outlined))
            #expect(button.accessibilityValue() as? String == (outlined ? "on" : "off"))
        }
    }
}

struct ToolbarPlacementTests {
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let size = CGSize(width: 260, height: 38)

    @Test(arguments: [
        ("normal: under", CGRect(x: 400, y: 300, width: 500, height: 300), CGPoint(x: 520, y: 252)),
        ("bottom edge: above", CGRect(x: 400, y: 20, width: 500, height: 300), CGPoint(x: 520, y: 330)),
        ("bottom-right corner", CGRect(x: 1340, y: 0, width: 100, height: 100), CGPoint(x: 1172, y: 110)),
        ("top-left corner, tiny", CGRect(x: 0, y: 890, width: 10, height: 10), CGPoint(x: 8, y: 842)),
        ("full screen: inside", CGRect(x: 0, y: 0, width: 1440, height: 900), CGPoint(x: 590, y: 8)),
        ("full height, narrow", CGRect(x: 700, y: 0, width: 20, height: 900), CGPoint(x: 580, y: 8)),
    ])
    func placement(name: String, target: CGRect, expected: CGPoint) {
        let origin = ToolbarPlacement.origin(for: size, target: target, in: screen)
        #expect(origin == expected)
        #expect(screen.contains(CGRect(origin: origin, size: size)))
    }
}
