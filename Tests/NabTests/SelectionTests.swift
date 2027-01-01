import CoreGraphics
import Testing
@testable import Nab

struct SelectionTests {
    let display = CGRect(x: 0, y: 0, width: 1440, height: 900)

    @Test(arguments: [
        (CGPoint(x: 100, y: 200), CGPoint(x: 400, y: 350)),
        (CGPoint(x: 400, y: 350), CGPoint(x: 100, y: 200)),
        (CGPoint(x: 100, y: 350), CGPoint(x: 400, y: 200)),
        (CGPoint(x: 400, y: 200), CGPoint(x: 100, y: 350)),
    ])
    func everyDirectionGivesTheSameArea(start: CGPoint, end: CGPoint) throws {
        let selection = try #require(Selection(from: start, to: end, on: display, scale: 2))
        #expect(selection.rect == CGRect(x: 100, y: 200, width: 300, height: 150))
        #expect(selection.pixels == CGRect(x: 200, y: 1100, width: 600, height: 300))
    }

    @Test func oneToOneScaleFlipsY() throws {
        let selection = try #require(Selection(
            from: CGPoint(x: 10, y: 890), to: CGPoint(x: 60, y: 870), on: display, scale: 1
        ))
        #expect(selection.pixels == CGRect(x: 10, y: 10, width: 50, height: 20))
    }

    @Test func dragPastTheEdgesIsClamped() throws {
        let selection = try #require(Selection(
            from: CGPoint(x: 1400, y: 50), to: CGPoint(x: 2000, y: -300), on: display, scale: 2
        ))
        #expect(selection.pixels == CGRect(x: 2800, y: 1700, width: 80, height: 100))
    }

    @Test func displayWithItsOwnOrigin() throws {
        let left = CGRect(x: -1920, y: 300, width: 1920, height: 1080)
        let selection = try #require(Selection(
            from: CGPoint(x: -1900, y: 1370), to: CGPoint(x: 500, y: 1270), on: left, scale: 1
        ))
        #expect(selection.rect == CGRect(x: 20, y: 970, width: 1900, height: 100))
        #expect(selection.pixels == CGRect(x: 20, y: 10, width: 1900, height: 100))
    }

    @Test func fractionalPointsSnapToWholePixels() throws {
        let selection = try #require(Selection(
            from: CGPoint(x: 10.2, y: 10.2), to: CGPoint(x: 20.3, y: 20.3), on: display, scale: 2
        ))
        #expect(selection.rect == CGRect(x: 10, y: 10, width: 10.5, height: 10.5))
        #expect(selection.pixels == CGRect(x: 20, y: 1759, width: 21, height: 21))
    }

    @Test func tinyDragAndFlatDragAreNotSelections() {
        let start = CGPoint(x: 100, y: 100)
        #expect(Selection(from: start, to: CGPoint(x: 102, y: 102), on: display, scale: 2) == nil)
        #expect(Selection(from: start, to: CGPoint(x: 300, y: 100), on: display, scale: 2) == nil)
    }

    @Test func aWindowAtAFractionalPlaceHasAsManyPixelsAsItsRect() throws {
        let window = CGRect(x: 100.4, y: 50.3, width: 300.2, height: 200.4)
        for scale in [1, 2] as [CGFloat] {
            let whole = Selection.pixels(of: window, on: display, scale: scale)
            let selection = try #require(Selection(window, on: display, scale: scale))
            #expect(whole == selection.pixels)
            #expect(selection.rect.width * scale == whole.width && selection.rect.height * scale == whole.height)
        }
    }

    @Test func aWindowAcrossTwoDisplaysHasOneSize() {
        let right = CGRect(x: 1440, y: -900, width: 1440, height: 900)
        for place in stride(from: 1200, through: 1202, by: 0.125) {
            let window = CGRect(x: place, y: place - 1400, width: 400, height: 300.5)
            for scale in [1, 2] as [CGFloat] {
                #expect(
                    Selection.pixels(of: window, on: display, scale: scale).size
                        == Selection.pixels(of: window, on: right, scale: scale).size
                )
            }
        }
    }
}
