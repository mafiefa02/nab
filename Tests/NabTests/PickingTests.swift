import CoreGraphics
import Foundation
import Testing
@testable import Nab

struct PickingTests {
    let front = Window(id: 1, frame: CGRect(x: 100, y: 100, width: 300, height: 200))
    let middle = Window(id: 2, frame: CGRect(x: 300, y: 200, width: 300, height: 200))
    let back = Window(id: 3, frame: CGRect(x: -500, y: 0, width: 200, height: 200))
    var stack: WindowStack { WindowStack(windows: [front, middle, back]) }

    @Test func overlappingWindowsGiveTheFrontOne() {
        #expect(stack.window(at: CGPoint(x: 350, y: 250)) == front)
        #expect(stack.window(at: CGPoint(x: 450, y: 250)) == middle)
        #expect(stack.window(at: CGPoint(x: 700, y: 50)) == nil)
    }

    @Test func tabStepsFrontToBackAndWraps() {
        #expect(stack.next(after: nil, backwards: false) == front)
        #expect(stack.next(after: front, backwards: false) == middle)
        #expect(stack.next(after: back, backwards: false) == front)
        #expect(stack.next(after: front, backwards: true) == back)
        #expect(stack.next(after: nil, backwards: true) == back)
        #expect(WindowStack(windows: []).next(after: nil, backwards: false) == nil)
    }

    @Test func windowFramesFlipAroundThePrimaryDisplay() {
        let onPrimary = CGRect(x: 10, y: 30, width: 200, height: 100)
        #expect(WindowStack.appKitFrame(onPrimary, primaryHeight: 900) == CGRect(x: 10, y: 770, width: 200, height: 100))
        // A 1080 pt display to the left whose top is 200 pt above the primary's.
        let onSecond = CGRect(x: -1900, y: -200, width: 400, height: 300)
        #expect(WindowStack.appKitFrame(onSecond, primaryHeight: 900) == CGRect(x: -1900, y: 800, width: 400, height: 300))
    }

    @Test func aWindowIsCoveredByAnythingInFrontButThePointer() {
        func entry(_ id: CGWindowID, _ frame: CGRect, layer: Int = 0, alpha: Double = 1) -> [CFString: Any] {
            [kCGWindowNumber: id, kCGWindowLayer: layer, kCGWindowAlpha: alpha, kCGWindowBounds: frame.dictionaryRepresentation]
        }
        let stack = WindowStack(list: [
            entry(1, CGRect(x: 50, y: 50, width: 20, height: 20), layer: Int(CGWindowLevelForKey(.cursorWindow))),
            entry(2, CGRect(x: 0, y: 0, width: 900, height: 900), alpha: 0),
            entry(3, CGRect(x: 500, y: 0, width: 200, height: 50), layer: 101), // a menu
            entry(4, CGRect(x: 0, y: 0, width: 300, height: 300)),
            entry(5, CGRect(x: 300, y: 0, width: 200, height: 300)), // side by side with 4 and the menu
            entry(6, CGRect(x: 600, y: 0, width: 200, height: 300)),
            entry(7, CGRect(x: 290, y: 0, width: 100, height: 300)),
        ], primaryHeight: 900)
        #expect(stack.windows.map(\.id) == [4, 5, 6, 7])
        #expect(stack.windows.map(\.isCovered) == [false, false, true, true])
    }

    @Test @MainActor func aWindowIsCutFromTheStillInItsOwnShape() throws {
        func image(_ pixels: [[UInt8]]) throws -> CGImage {
            let context = try #require(CGContext(
                data: nil, width: 3, height: 1, bitsPerComponent: 8, bytesPerRow: 12,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            for (index, byte) in pixels.joined().enumerated() { context.data?.storeBytes(of: byte, toByteOffset: index, as: UInt8.self) }
            return try #require(context.makeImage())
        }
        let frame = CGRect(x: 0, y: 0, width: 3, height: 1)
        let still = try image([[10, 20, 30, 255], [40, 50, 60, 255], [70, 80, 90, 255]])
        let own = try image([[0, 0, 0, 0], [100, 100, 100, 128], [200, 200, 200, 255]])
        let display = FrozenDisplay(frame: frame, visibleFrame: frame, scale: 1, image: still)
        let selection = try #require(Selection(frame, on: frame, scale: 1))
        let picture = try #require(Picture(cropping: display, to: selection, shapedBy: own))
        let bytes = try #require(picture.image.dataProvider?.data as Data?)
        #expect(Array(bytes.prefix(12)) == [0, 0, 0, 0, 100, 100, 100, 128, 70, 80, 90, 255])
    }

    @Test func aWindowMovesBesideAnotherOnTheRoomierSide() {
        let bounds = CGRect(x: 0, y: 0, width: 1440, height: 800)
        let own = CGRect(x: 550, y: 300, width: 340, height: 200)
        let onTheRight = CGRect(x: 700, y: 100, width: 700, height: 600)
        #expect(own.beside(onTheRight, in: bounds, gap: 10) == CGRect(x: 350, y: 300, width: 340, height: 200))
        let onTheLeft = CGRect(x: 40, y: 100, width: 700, height: 600)
        #expect(own.beside(onTheLeft, in: bounds, gap: 10) == CGRect(x: 750, y: 300, width: 340, height: 200))
        let apart = CGRect(x: 900, y: 100, width: 500, height: 600)
        #expect(own.beside(apart, in: bounds, gap: 10) == own)
        // With too little room on both sides, it stays whole and covers as little as it can.
        let wide = CGRect(x: 200, y: 100, width: 1140, height: 600)
        #expect(own.offsetBy(dx: 0, dy: -250).beside(wide, in: bounds, gap: 10) == CGRect(x: 0, y: 50, width: 340, height: 200))
        #expect(own.offsetBy(dx: 0, dy: 350).beside(wide, in: bounds, gap: 10) == CGRect(x: 0, y: 600, width: 340, height: 200))
    }

    @Test func aPressIsAClickUntilItMovesFarEnough() {
        var press = Press(at: CGPoint(x: 10, y: 10))
        press.move(to: CGPoint(x: 12, y: 11))
        #expect(!press.isDrag)
        press.move(to: CGPoint(x: 13, y: 10))
        #expect(press.isDrag)
        press.move(to: CGPoint(x: 10, y: 10))
        #expect(press.isDrag)
    }

    @Test func heldArrowsCrossTheScreenInAboutASecondAndAHalf() {
        var motion = ArrowMotion()
        motion.press(.right)
        motion.press(.up)
        var travelled = CGPoint.zero
        for _ in 0..<6 { travelled = travelled + motion.advance(by: 1 / 60) }
        #expect(travelled == .zero)
        var seconds = 0.1
        while travelled.x < 1440 {
            travelled = travelled + motion.advance(by: 1 / 60)
            seconds += 1 / 60
        }
        #expect(abs(seconds - 1.5) < 0.1)
        #expect(travelled.x == travelled.y)
    }
}
