import CoreGraphics
import Testing
@testable import Cuplik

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

    @Test(arguments: [1, 2] as [CGFloat])
    func exportKeepsEveryPixelOutsideTheMarks(scale: CGFloat) throws {
        let picture = try picture(scale: scale)
        let marks: [Mark] = [
            .text("Hi", topLeft: CGPoint(x: 10, y: 95), .red),
            .arrow(from: CGPoint(x: 20, y: 50), to: CGPoint(x: 90, y: 60), .white),
            .box(CGRect(x: 100, y: 40, width: 60, height: 40), .black),
            .blur(CGRect(x: 100, y: 40, width: 60, height: 40)),
        ]
        let image = try #require(Markup.render(picture, marks: marks))
        #expect(image.width == Int(200 * scale))
        #expect(image.height == Int(100 * scale))
        let bottom = Int(95 * scale)
        #expect(try row(bottom, of: image) == row(bottom, of: picture.image))
    }

    @Test(arguments: [1, 2] as [CGFloat])
    func blurLeavesOnlyFlatBlocks(scale: CGFloat) throws {
        let picture = try picture(scale: scale)
        let rect = CGRect(x: 40, y: 20, width: 96, height: 60)
        let image = try #require(Markup.render(picture, marks: [.blur(rect)]))
        let values = try row(Int(50 * scale), of: image)
        let inside = values[Int(rect.minX * scale)..<Int(rect.maxX * scale)]
        #expect(inside.allSatisfy { abs(Int($0) - 128) <= 8 })
        #expect(values.prefix(8) == [0, 0, 255, 255, 0, 0, 255, 255])
    }

    @Test func blurBlocksGrowWithTheArea() {
        #expect(Markup.blockSide(for: CGSize(width: 300, height: 20)) == 16)
        #expect(Markup.blockSide(for: CGSize(width: 300, height: 120)) == 30)
        #expect(Markup.blockSide(for: CGSize(width: 1440, height: 900)) == 64)
    }

    @Test func undoAndRedo() {
        let first = Mark.blur(CGRect(x: 0, y: 0, width: 10, height: 10))
        let second = Mark.box(CGRect(x: 0, y: 0, width: 10, height: 10), .red)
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
