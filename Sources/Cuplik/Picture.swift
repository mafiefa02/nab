import CoreGraphics

/// The image being edited and where it sits on its display.
struct Picture {
    let image: CGImage
    /// Points from the display's bottom-left corner.
    let rect: CGRect
    let display: FrozenDisplay

    var scale: CGFloat { display.scale }

    init(image: CGImage, rect: CGRect, display: FrozenDisplay) {
        self.image = image
        self.rect = rect
        self.display = display
    }

    init?(cropping display: FrozenDisplay, to selection: Selection) {
        guard let image = display.image.cropping(to: selection.pixels) else { return nil }
        self.init(image: image, rect: selection.rect, display: display)
    }
}
