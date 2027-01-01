import AppKit
import Testing
@testable import Nab

@MainActor
struct BrandTests {
    @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
    func textColoursAreReadable(on name: NSAppearance.Name) {
        NSAppearance(named: name)!.performAsCurrentDrawingAppearance {
            #expect(contrast(Brand.ink, Brand.paper) >= 4.5)
            #expect(contrast(Brand.quietInk, Brand.paper) >= 4.5)
            #expect(contrast(Brand.accent, Brand.paper) >= 4.5)
            #expect(contrast(Brand.onAccent, Brand.accent) >= 4.5)
        }
    }

    /// The overlay is always dark, so its light has the colours of a dark window.
    @Test func theLightHasTheDarkColoursOfTheBrand() {
        for (fixed, dynamic) in [(Brand.lime, Brand.shine), (Brand.mint, Brand.accent)] {
            var dark: CGColor?
            NSAppearance(named: .darkAqua)!.performAsCurrentDrawingAppearance { dark = dynamic.cgColor }
            for name in [NSAppearance.Name.aqua, .darkAqua] {
                NSAppearance(named: name)!.performAsCurrentDrawingAppearance { #expect(fixed.cgColor == dark) }
            }
        }
    }

    private func contrast(_ a: NSColor, _ b: NSColor) -> CGFloat {
        let (light, dark) = (max(luminance(a), luminance(b)), min(luminance(a), luminance(b)))
        return (light + 0.05) / (dark + 0.05)
    }

    private func luminance(_ colour: NSColor) -> CGFloat {
        let rgb = colour.usingColorSpace(.sRGB)!
        func linear(_ c: CGFloat) -> CGFloat { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(rgb.redComponent) + 0.7152 * linear(rgb.greenComponent) + 0.0722 * linear(rgb.blueComponent)
    }
}
