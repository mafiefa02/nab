import CoreGraphics
import Testing
@testable import Cuplik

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
