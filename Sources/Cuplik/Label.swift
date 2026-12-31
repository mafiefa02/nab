import AppKit

/// A small dark tag, for the size of an area and for the names of tools.
struct Label {
    private static let padding = CGSize(width: 6, height: 3)

    let layer = CALayer()
    private let text = CATextLayer()

    init(scale: CGFloat) {
        layer.backgroundColor = NSColor.black.withAlphaComponent(0.75).cgColor
        layer.cornerRadius = 4
        text.contentsScale = scale
        layer.addSublayer(text)
    }

    /// `place` gets the tag's size and returns its bottom-left corner.
    func show(_ string: String, place: (CGSize) -> CGPoint) {
        let string = NSAttributedString(string: string, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
            .foregroundColor: NSColor.white,
        ])
        let textSize = string.size()
        let size = CGSize(
            width: ceil(textSize.width) + 2 * Self.padding.width,
            height: ceil(textSize.height) + 2 * Self.padding.height
        )
        let origin = place(size)
        layer.frame = CGRect(origin: CGPoint(x: origin.x.rounded(), y: origin.y.rounded()), size: size)
        text.string = string
        text.frame = CGRect(origin: .zero, size: size).insetBy(dx: Self.padding.width, dy: Self.padding.height)
    }
}

func withoutAnimation(_ change: () -> Void) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    change()
    CATransaction.commit()
}
