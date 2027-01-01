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

    private func wait(for window: Window, in screen: FrozenScreen) -> Task<Void, Never> {
        Task { _ = await screen.pictures(of: window) }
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
        await pick.value
        #expect(mac.asked == asked)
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
