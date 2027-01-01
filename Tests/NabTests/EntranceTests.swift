import AppKit
import Testing
@testable import Nab

/// The light that closes in when a capture starts.
@MainActor
struct EntranceTests {
    private let window = Window(id: 1, frame: CGRect(x: 100, y: 100, width: 200, height: 150))
    private let display: FrozenDisplay
    private let screen: FrozenScreen
    private let stage: Stage

    init() throws {
        let frame = CGRect(x: 0, y: 0, width: 400, height: 300)
        display = FrozenDisplay(frame: frame, visibleFrame: frame, scale: 1, image: try Self.solid(400, 300))
        screen = FrozenScreen(displays: [display], stack: WindowStack(windows: [window]), windows: WindowPictures())
        stage = Stage(screen) {}
    }

    private static func solid(_ width: Int, _ height: Int) throws -> CGImage {
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(.white)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return try #require(context.makeImage())
    }

    /// The light on the edge of the display, then the one around the target.
    private var lights: [CAGradientLayer] { stage.overlays[0].view.layer?.sublayers?.compactMap { $0 as? CAGradientLayer } ?? [] }

    @Test(.disabled { @MainActor in Comfort.current.increasesContrast }) func movingOverNoWindowLeavesTheEntranceAlone() throws {
        defer { stage.close() }
        let edge = try #require(lights.first)
        let picker = Picker(screen, on: stage) { _ in }
        stage.input = picker
        // Wherever the real pointer is, this is over no window. It may also be the first highlight without one.
        picker.move(to: CGPoint(x: 20, y: 20))
        let calming = CABasicAnimation(keyPath: "opacity")
        calming.duration = 60
        edge.add(calming, forKey: "calming")
        picker.move(to: CGPoint(x: 21, y: 20))
        #expect(edge.animation(forKey: "calming") != nil)

        // A window, and a drag, still take the light away from the edge, and it still comes back.
        picker.move(to: CGPoint(x: 150, y: 150))
        #expect(edge.opacity == 0)
        picker.move(to: CGPoint(x: 20, y: 20))
        #expect(edge.opacity > 0)
        picker.press(at: CGPoint(x: 20, y: 20))
        picker.move(to: CGPoint(x: 60, y: 60))
        #expect(edge.opacity == 0)
        picker.cancelPress()
        #expect(edge.opacity > 0)
    }

    @Test(.disabled { @MainActor in Comfort.current.increasesContrast || Comfort.current.reducesMotion })
    func theLightHasOneShapeWhenTheWindowTurnsOutToBeSquare() throws {
        defer { stage.close() }
        let mask = try #require(lights.last?.mask)
        /// The pictures between which the light changes on its way.
        func sizes() throws -> [Int] {
            let change = try #require(mask.animation(forKey: "calming") as? CABasicAnimation)
            return [change.fromValue, mask.contents].map { ($0 as! CGImage).width }
        }
        stage.highlight(window.frame, as: .window, cornerRadius: Picker.usualRadius)
        let usual = try sizes()
        #expect(usual[0] == usual[1])
        stage.overlays[0].view.show(Picture(image: try Self.solid(200, 150), rect: window.frame, display: display))
        let square = try sizes()
        #expect(square[1] < usual[1])
        #expect(square[0] == square[1])
    }
}
