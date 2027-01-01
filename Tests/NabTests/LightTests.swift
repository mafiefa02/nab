import AppKit
import Testing
@testable import Nab

@MainActor
struct LightTests {
    private let display = CGRect(x: 0, y: 0, width: 1440, height: 900)
    private let reach = LightStyle.window.reach

    private func place(_ target: CGRect, beside others: [CGRect] = [], reach: CGFloat = LightStyle.window.reach) -> LightPlace {
        LightPlace(around: target, on: display, beside: others, reach: reach)
    }

    @Test func linesGoAroundATargetAwayFromTheEdge() {
        let target = CGRect(x: 3, y: 100, width: 600, height: 400)
        #expect(place(target).hole == target)
        #expect(place(target).inward == [])
    }

    @Test func onlyTheSidesAtTheEdgeMoveIn() {
        let corner = place(CGRect(x: 0, y: 500, width: 600, height: 400))
        #expect(corner.hole == CGRect(x: 3, y: 500, width: 597, height: 397))
        #expect(corner.inward == [.left, .top])
        let near = place(CGRect(x: 838, y: 2, width: 600, height: 400))
        #expect(near.hole == CGRect(x: 838, y: 3, width: 599, height: 399))
        #expect(near.inward == [.right, .bottom])
        let past = place(CGRect(x: 1200, y: 100, width: 600, height: 400))
        #expect(past.hole == CGRect(x: 1200, y: 100, width: 237, height: 400))
        #expect(past.inward == .right)
    }

    @Test(arguments: [LightStyle.window, .area, .contrast])
    func aTargetThatFillsTheDisplayHasAllLinesOnIt(_ style: LightStyle) {
        let full = place(display, reach: style.reach)
        #expect(full.inward == .all)
        #expect(full.hole.insetBy(dx: -style.reach, dy: -style.reach) == display)
    }

    @Test func aWindowAcrossTwoDisplaysHasNoLineAlongTheJoin() {
        let right = CGRect(x: 1440, y: 0, width: 1920, height: 1080)
        let window = CGRect(x: 1000, y: 0, width: 800, height: 900)
        let here = place(window, beside: [right])
        #expect(here.inward == [.bottom, .top])
        #expect(here.hole == CGRect(x: 1000, y: 3, width: 800, height: 894))
        let there = LightPlace(around: window, on: right, beside: [display], reach: reach)
        #expect(there.inward == .bottom)
        #expect(there.hole == CGRect(x: 1000, y: 3, width: 800, height: 897))
    }

    /// The other display is lower, so beside this window there is nothing.
    @Test func anEdgeIsOuterWhereNoDisplayGoesOn() {
        let low = CGRect(x: 1440, y: -600, width: 1000, height: 700)
        #expect(place(CGRect(x: 1000, y: 200, width: 440, height: 300), beside: [low]).inward == .right)
        #expect(place(CGRect(x: 1000, y: 50, width: 440, height: 300), beside: [low]).inward == [])
    }

    @Test func aTargetIsNeverLessThanNothing() {
        for width in stride(from: 0.5, through: 12, by: 0.5) {
            for x in [0, 1, 1440 - width] {
                let hole = place(CGRect(x: x, y: 200, width: width, height: 300)).hole
                #expect(hole.width >= 0 && hole.height == 300)
            }
        }
        #expect(place(CGRect(x: 0, y: 0, width: 2, height: 300)).inward == .bottom)
        // Only 2 pt of it are on the display.
        #expect(place(CGRect(x: -598, y: 200, width: 600, height: 300)).inward == [])
    }

    @Test func twoCornersFitAlongASide() {
        #expect(LightMask.radius(16, fitting: CGSize(width: 600, height: 400)) == 16)
        #expect(LightMask.radius(15.8, fitting: CGSize(width: 600, height: 400)) == 16)
        #expect(LightMask.radius(26, fitting: CGSize(width: 400, height: 40)) == 13)
        #expect(LightMask.radius(0, fitting: CGSize(width: 2, height: 2)) == 0)
    }

    /// Otherwise Core Animation squeezes the corners.
    @Test(arguments: [1.0, 2.0] as [CGFloat])
    func aMaskIsNeverLargerThanWhatItIsStretchedOver(scale: CGFloat) throws {
        for side in stride(from: 40, through: 120, by: 1) as StrideThrough<CGFloat> {
            for radius in [0, 10, 16, 26] as [CGFloat] {
                let radius = LightMask.radius(radius, fitting: CGSize(width: side, height: 400))
                let mask = try #require(LightMask.mask(.window, radius: radius, scale: scale))
                #expect(CGFloat(mask.image.width) <= (side + 2 * mask.margin) * scale + 1)
            }
        }
    }

    /// While the light closes in, one picture turns into the other. They must lie on each other.
    @Test(arguments: [[], .left, .all] as [Sides])
    func theStrongLightFitsOnTheCalmOne(inward: Sides) throws {
        for radius in [0, 16, 26] as [CGFloat] {
            let strong = try #require(LightMask.mask(.entering, radius: radius, inward: inward, scale: 2))
            let calm = try #require(LightMask.mask(.window, radius: radius, inward: inward, scale: 2))
            #expect(strong.margin == calm.margin && strong.center == calm.center && strong.image.width == calm.image.width)
        }
    }

    @Test(arguments: [LightStyle.window, .entering, .area])
    func noLightFallsOnTheTarget(_ style: LightStyle) throws {
        let mask = try #require(LightMask.mask(style, radius: 16, scale: 2))
        let pixels = try #require(Bitmap(mask.image)), middle = pixels.width / 2
        func solid(_ outset: CGFloat) -> UInt8 { pixels.pixels[(middle * pixels.width + Int((mask.margin - outset) * 2)) * 4 + 3] }
        #expect(solid(-0.5) == 0 && solid(0.5) == 0)
        let ring = UInt8((255 * style.solidity).rounded())
        #expect(solid(1.5) == ring && solid(style.reach) == ring)
        #expect((1...254).contains(solid(style.reach + 1)))
        #expect(solid(style.reach + 1) < ring)
        #expect(pixels.pixels[3] == 0)
    }

    @Test func eachSubjectHasItsOwnLight() {
        #expect(LightStyle.of(.window, increasesContrast: false) == .window)
        #expect(LightStyle.of(.area, increasesContrast: false) == .area)
        let picture = LightStyle.of(.picture, increasesContrast: false)
        #expect(picture.ring == 2 && picture.strength == 0)
        #expect([LightStyle.window.reach, LightStyle.area.reach, LightStyle.contrast.reach] == [3, 3, 6])
        for subject in [Subject.window, .area, .picture] {
            #expect(LightStyle.of(subject, increasesContrast: true) == .contrast)
        }
    }
}
