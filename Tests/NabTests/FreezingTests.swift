import CoreGraphics
import Foundation
import Testing
@testable import Nab

/// What a frozen window is made of. Every letter is a colour, and a picture is drawn with them.
@MainActor struct WindowPictureTests {
    private static let colors: [Character: [UInt8]] = [
        ".": [0, 0, 0, 0], "b": [0, 0, 250, 255], // nothing, and the desktop behind the window
        "w": [200, 100, 50, 255], "x": [10, 20, 30, 255], // the window at the shortcut, and something in it
        "N": [90, 90, 90, 255], "n": [45, 45, 45, 128], // the window a moment later, solid and half clear
        "h": [100, 50, 25, 128], // half of w
    ]

    private func image(_ rows: [String]) throws -> CGImage {
        let (width, height) = (rows[0].count, rows.count)
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        for (index, byte) in rows.joined().flatMap({ Self.colors[$0]! }).enumerated() {
            context.data?.storeBytes(of: byte, toByteOffset: index, as: UInt8.self)
        }
        return try #require(context.makeImage())
    }

    private func cut(still: [String], own: [String]) throws -> [String]? {
        let frame = CGRect(x: 0, y: 0, width: still[0].count, height: still.count)
        let display = FrozenDisplay(frame: frame, visibleFrame: frame, scale: 1, image: try image(still))
        let selection = try #require(Selection(frame, on: frame, scale: 1))
        guard let cut = Picture(cropping: display, to: selection, shapedBy: try image(own)) else { return nil }
        let bytes = try #require(cut.image.dataProvider?.data as Data?)
        return (0..<cut.image.height).map { row in
            String((0..<cut.image.width).map { column in
                let start = row * cut.image.bytesPerRow + column * 4
                return Self.colors.first { $0.value == Array(bytes[start..<start + 4]) }?.key ?? "?"
            })
        }
    }

    @Test func aSolidWindowIsTheStillWithoutWhatIsBehindItsCorners() throws {
        let picture = try cut(
            still: ["bbwwb", "bwwwb", "wwxww", "wwwww", "bwwwb"],
            own: [".nNn.", "nNNNn", "NNNNN", "NNNNN", "nNNN."]
        )
        #expect(picture == [".hwh.", "hwwwh", "wwxww", "wwwww", "hwww."])
    }

    @Test func aWindowTheStillShowsThingsThroughIsNotCutFromIt() throws {
        // Something solid moved from left to right in a window that is clear otherwise.
        #expect(try cut(still: ["wwbb", "wwbb"], own: ["..NN", "..NN"]) == nil)
        #expect(try cut(still: ["bwbb", "wwbb", "bbbb"], own: ["....", ".NN.", "...."]) == nil)
        // Half clear as a whole, or in a hole, or along a whole side.
        #expect(try cut(still: ["xxxx", "xxxx"], own: ["nnnn", "nnnn"]) == nil)
        #expect(try cut(still: ["wwww", "wxww"], own: ["NNNN", "NnNN"]) == nil)
        let tall = 200
        #expect(try cut(
            still: Array(repeating: "xwww", count: tall), own: Array(repeating: "nNNN", count: tall)
        ) == nil)
    }
}

/// The parts of a window on the displays it touches, with a stand-in for macOS that draws what it is told to.
@MainActor struct WindowPartsTests {
    private typealias Pixel = [UInt8]
    private static let still: Pixel = [240, 0, 0, 255], later: Pixel = [0, 240, 0, 255], laterGlass: Pixel = [0, 120, 0, 128]
    private static let clear: Pixel = [0, 0, 0, 0], other: Pixel = [0, 0, 240, 255]

    @MainActor private final class FakeMac {
        struct Refused: Error {}
        private(set) var asked: [Int] = []
        var answer: (Int, Int) -> Pixel = { _, _ in later }
        var refuses = false

        func capture(_ pixels: CGSize) throws -> CGImage {
            asked.append(Int(pixels.width))
            if refuses { throw Refused() }
            return image(Int(pixels.width), Int(pixels.height), answer)
        }
    }

    private static func image(_ width: Int, _ height: Int, _ pixel: (Int, Int) -> Pixel) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        for y in 0..<height {
            for x in 0..<width {
                for (channel, byte) in pixel(x, y).enumerated() {
                    context.data!.storeBytes(of: byte, toByteOffset: (y * width + x) * 4 + channel, as: UInt8.self)
                }
            }
        }
        return context.makeImage()!
    }

    /// 200 by 200 points, side by side from left to right.
    private func display(_ place: Int, scale: CGFloat = 1, _ color: @escaping (Int, Int) -> Pixel = { _, _ in still }) -> FrozenDisplay {
        let frame = CGRect(x: 200 * place, y: 0, width: 200, height: 200), side = Int(200 * scale)
        return FrozenDisplay(frame: frame, visibleFrame: frame, scale: scale, image: Self.image(side, side, color))
    }

    private func window(x: CGFloat, width: CGFloat = 160, isCovered: Bool = false) -> Window {
        Window(id: 1, frame: CGRect(x: x, y: 20, width: width, height: 160), isCovered: isCovered)
    }

    private func pixel(_ picture: Picture, _ x: Int, _ y: Int) throws -> Pixel {
        let bytes = try #require(picture.image.dataProvider?.data as Data?), start = y * picture.image.bytesPerRow + x * 4
        return Array(bytes[start..<start + 4])
    }

    private func middles(_ pictures: [Picture]) throws -> [Pixel] {
        try pictures.map { try pixel($0, $0.image.width / 2, $0.image.height / 2) }
    }

    /// Solid, with the corners of a circle.
    private static func round(_ radius: Int, _ width: Int, _ height: Int) -> (Int, Int) -> Pixel {
        { x, y in
            let dx = max(0, radius - min(x, width - 1 - x)), dy = max(0, radius - min(y, height - 1 - y))
            return dx * dx + dy * dy > radius * radius ? clear : later
        }
    }

    @Test func aSolidWindowAcrossTwoDisplaysIsTheStillOnBoth() async throws {
        let mac = FakeMac()
        mac.answer = Self.round(12, 160, 160)
        let pictures = await ScreenFreezer.pictures(of: window(x: 120), on: [display(0), display(1)], capture: mac.capture)
        #expect(try middles(pictures) == [Self.still, Self.still])
        #expect(try pixel(pictures[0], 0, 0) == Self.clear)
    }

    @Test func aWindowThatIsPartlyGlassIsOneMomentOnBothDisplays() async throws {
        let mac = FakeMac()
        mac.answer = { x, _ in x < 80 ? Self.later : Self.laterGlass }
        let pictures = await ScreenFreezer.pictures(of: window(x: 120), on: [display(0), display(1)], capture: mac.capture)
        #expect(try middles(pictures) == [Self.later, Self.laterGlass])
    }

    @Test func aWindowWithASliverOnAnotherDisplayIsOneMoment() async throws {
        let mac = FakeMac()
        mac.answer = Self.round(12, 160, 160)
        for sliver in [1, 4, 11, 12, 30] as [CGFloat] {
            let pictures = await ScreenFreezer.pictures(
                of: window(x: 200 - sliver), on: [display(0), display(1)], capture: mac.capture
            )
            #expect(pictures.map(\.rect.width) == [sliver, 160 - sliver])
            #expect(Set(try middles(pictures)).count == 1, "\(sliver) points on the other display")
        }
    }

    @Test func aWindowAcrossDisplaysOfDifferentSharpnessIsCapturedOnce() async throws {
        let mac = FakeMac()
        // Each request shows a later moment.
        mac.answer = { [unowned mac] _, _ in mac.asked.count == 1 ? Self.later : Self.other }
        let pictures = await ScreenFreezer.pictures(
            of: window(x: 120, isCovered: true), on: [display(0), display(1, scale: 2)], capture: mac.capture
        )
        #expect(pictures.map(\.image.width) == [80, 160])
        #expect(try middles(pictures) == [Self.later, Self.later])
        #expect(mac.asked.count == 1)
    }

    @Test func aSolidWindowAcrossDisplaysOfDifferentSharpnessIsTheStillOnBoth() async throws {
        for (left, right) in [(1, 2), (2, 1)] as [(CGFloat, CGFloat)] {
            for x in [110, 130] as [CGFloat] {
                let mac = FakeMac()
                mac.answer = { [unowned mac] x, y in Self.round(mac.asked[0] * 12 / 160, mac.asked[0], mac.asked[0])(x, y) }
                let pictures = await ScreenFreezer.pictures(
                    of: window(x: x), on: [display(0, scale: left), display(1, scale: right)], capture: mac.capture
                )
                #expect(try middles(pictures) == [Self.still, Self.still], "\(left) and \(right), from \(x)")
                #expect(try pixel(pictures[0], 0, 0) == Self.clear)
                #expect(mac.asked.count == 1)
            }
        }
    }

    @Test func aCoveredWindowThatCannotBeCapturedIsNeverTheOneInFrontOfIt() async {
        let mac = FakeMac()
        mac.refuses = true
        let pictures = await ScreenFreezer.pictures(
            of: window(x: 120, isCovered: true), on: [display(0), display(1)], capture: mac.capture
        )
        #expect(pictures.isEmpty)
        #expect(mac.asked.count == 1)
    }

    @Test func aWindowInPlainViewThatCannotBeCapturedIsTheStill() async throws {
        let mac = FakeMac()
        mac.refuses = true
        let pictures = await ScreenFreezer.pictures(of: window(x: 120), on: [display(0), display(1)], capture: mac.capture)
        #expect(try middles(pictures) == [Self.still, Self.still])
        #expect(mac.asked.count == 1)
    }

    @Test func aWindowAtAFractionalPlaceKeepsEveryColumn() async throws {
        let mac = FakeMac()
        mac.answer = { x, _ in [UInt8(x), 0, 0, 255] }
        for x in [120.25, 120.5, 120.75] as [CGFloat] {
            let pictures = await ScreenFreezer.pictures(
                of: window(x: x, isCovered: true), on: [display(0), display(1)], capture: mac.capture
            )
            #expect(pictures.map(\.image.width) == pictures.map { Int($0.rect.width) })
            let columns = try pictures.flatMap { picture in try (0..<picture.image.width).map { try pixel(picture, $0, 50)[0] } }
            #expect(columns == (0..<160).map { UInt8($0) })
        }
    }

    @Test func aFractionalPlaceDoesNotMakeASolidWindowLater() async throws {
        let mac = FakeMac()
        let pictures = await ScreenFreezer.pictures(of: window(x: 120.5), on: [display(0), display(1)], capture: mac.capture)
        #expect(try middles(pictures) == [Self.still, Self.still])
    }

    private static let glassParts: [(String, (Int, Int) -> Bool)] = [
        ("a strip along a whole side", { x, _ in x == 0 }),
        ("a strip along the top", { _, y in y == 0 }),
        ("a strip along half a side", { x, y in x == 0 && y < 40 }),
        ("a line around a corner", { x, y in x == 0 && y < 40 || y == 0 && x < 40 }),
        ("a notch in a side", { x, y in x < 15 && (20..<25).contains(y) }),
        ("a badge in a corner", { x, y in x < 30 && y < 30 }),
        ("a badge with a round corner", { x, y in x < 30 && y < 30 && (30 - x) * (30 - x) + (30 - y) * (30 - y) > 900 }),
        ("a hole", { x, y in (70..<90).contains(x) && (70..<90).contains(y) }),
    ]

    @Test func aWindowThatIsSeeThroughAnywhereIsItsOwnPicture() async throws {
        for (what, isGlass) in Self.glassParts {
            let mac = FakeMac()
            mac.answer = { x, y in isGlass(x, y) ? Self.laterGlass : Self.later }
            // Narrower and wider than two of the squares in which a corner may be.
            for width in [100, 160] as [CGFloat] {
                let pictures = await ScreenFreezer.pictures(of: window(x: 10, width: width), on: [display(0)], capture: mac.capture)
                #expect(try pixel(pictures[0], 50, 120) == Self.later, "\(what), in a window \(Int(width)) points wide")
            }
        }
    }

    /// How many pixels of each row macOS 27 cuts from a corner of a normal window, at two pixels to the point.
    private static let insets = [
        48, 27, 22, 19, 17, 15, 14, 13, 11, 10, 9, 8, 8, 7, 6, 5, 5, 4, 4, 3, 3, 3, 2, 2, 2, 2, 2,
    ] + Array(repeating: 1, count: 21)

    @Test func theCornersOfRealWindowsAreCutFromTheStill() async throws {
        let mac = FakeMac()
        mac.answer = { x, y in
            let (x, y) = (min(x, 199 - x), min(y, 319 - y))
            guard y < Self.insets.count, x < Self.insets[y] else { return Self.later }
            // The edge is as thick as macOS draws it: one step towards the middle it is solid.
            let isEdge = y + 1 >= Self.insets.count || x + 1 >= Self.insets[y + 1]
            return isEdge ? Self.laterGlass : Self.clear
        }
        let pictures = await ScreenFreezer.pictures(
            of: window(x: 20, width: 100), on: [display(0, scale: 2)], capture: mac.capture
        )
        #expect(try middles(pictures) == [Self.still])
        #expect(try pixel(pictures[0], 0, 0) == Self.clear)
        #expect(try pixel(pictures[0], 47, 0) == [120, 0, 0, 128])
        #expect(try pixel(pictures[0], 48, 0) == Self.still)
    }
}

/// The queue for the windows' own pictures, with a stand-in for macOS that answers only when told to.
@MainActor struct WindowQueueTests {
    @MainActor private final class FakeMac {
        private(set) var asked: [CGWindowID] = []
        private var answers: [CheckedContinuation<Void, Never>] = []

        func screen(windows count: Int) -> FrozenScreen {
            let windows = (1...count).map {
                Window(id: CGWindowID($0), frame: CGRect(x: 0, y: 0, width: 80, height: 80), isCovered: $0 > 1)
            }
            let pictures = WindowPictures()
            for window in windows {
                pictures.add(window) { [self] in
                    asked.append(window.id)
                    await withCheckedContinuation { answers.append($0) }
                    return []
                }
            }
            return FrozenScreen(displays: [], stack: WindowStack(windows: windows), windows: pictures)
        }

        func answerAll() {
            for answer in answers { answer.resume() }
            answers = []
        }
    }

    /// Lets everything that can run on the main actor do so.
    private func settle() async { for _ in 0..<200 { await Task.yield() } }

    private func wait(for window: Window, in screen: FrozenScreen) -> Task<[Picture], Never> {
        Task { await screen.pictures(of: window) }
    }

    @Test func closingTheStageStopsEveryCaptureThatHasNotStarted() async throws {
        let mac = FakeMac(), screen = mac.screen(windows: 20)
        let stage = Stage(screen) {}
        // As when a window is picked before its picture is there.
        let pick = wait(for: try #require(screen.stack.windows.last), in: screen)
        await settle()
        let asked = mac.asked
        #expect(asked.count == 2)
        pick.cancel()
        stage.close()
        for _ in 0..<20 {
            mac.answerAll()
            await settle()
        }
        #expect(await pick.value.isEmpty)
        #expect(mac.asked == asked)
        // Also for who asks only now.
        #expect(await screen.pictures(of: try #require(screen.stack.windows.last)).isEmpty)
    }

    @Test func theWindowSomeoneWaitsForGoesNext() async throws {
        let mac = FakeMac(), screen = mac.screen(windows: 20)
        let stage = Stage(screen) {}
        defer { stage.close(); mac.answerAll() }
        await settle()
        #expect(mac.asked == [1, 2])
        _ = wait(for: try #require(screen.stack.windows.last), in: screen)
        await settle()
        mac.answerAll()
        await settle()
        #expect(mac.asked == [1, 2, 20, 3])
    }
}
