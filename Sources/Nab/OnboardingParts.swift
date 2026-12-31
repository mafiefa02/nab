import AppKit

private typealias Style = OnboardingStyle

/// A row of keys, read aloud as words.
final class Keycaps: NSView {
    private static let names = [
        "⌃": "Control", "⌥": "Option", "⇧": "Shift", "⌘": "Command", "↩": "Return", "⇥": "Tab", "⌫": "Delete",
        "←": "Left Arrow", "→": "Right Arrow", "↑": "Up Arrow", "↓": "Down Arrow",
    ]

    private let caps: [Keycap]

    init(_ keys: [String]) {
        caps = keys.map(Keycap.init)
        super.init(frame: .zero)
        var x: CGFloat = 0
        for cap in caps {
            cap.frame.origin.x = x
            x = cap.frame.maxX + Style.keyGap
            addSubview(cap)
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityValue(keys.map { Self.names[$0] ?? $0 }.joined(separator: " "))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize { caps.last.map { CGSize(width: $0.frame.maxX, height: $0.frame.height) } ?? .zero }

    /// One after another, then up together, as a hand does it.
    func press() {
        let starts = caps.indices.map { Style.firstKey + Double($0) * Style.betweenKeys }
        let up = (starts.last ?? 0) + Style.keyTravel + Style.keysHeld
        for (cap, start) in zip(caps, starts) { cap.press(at: start, until: up) }
    }
}

/// The edge stays, and the top moves down onto it.
private final class Keycap: NSView {
    private let top: Top
    private let pressedTop: Top

    init(_ key: String) {
        top = Top(key, isPressed: false)
        pressedTop = Top(key, isPressed: true)
        super.init(frame: CGRect(x: 0, y: 0, width: top.frame.width, height: Style.keySide + Style.keyDepth))
        for view in [top, pressedTop] {
            view.frame.origin.y = Style.keyDepth
            view.wantsLayer = true
            addSubview(view)
        }
        pressedTop.alphaValue = 0
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        // Only the part under the top, because the line colour is see-through and would add up.
        let edge = NSBezierPath(roundedRect: CGRect(x: 0, y: 0, width: bounds.width, height: Style.keySide), xRadius: Style.keyRadius, yRadius: Style.keyRadius)
        edge.append(NSBezierPath(roundedRect: top.frame, xRadius: Style.keyRadius, yRadius: Style.keyRadius).reversed)
        NSBezierPath(rect: CGRect(x: 0, y: 0, width: bounds.width, height: Style.keySide / 2)).addClip()
        Style.line.setFill()
        edge.fill()
    }

    func press(at start: TimeInterval, until up: TimeInterval) {
        let end = up + Style.keyTravel
        func animation(_ key: String, down: CGFloat, up rest: CGFloat) -> CAAnimation {
            let animation = CAKeyframeAnimation(keyPath: key)
            animation.values = [rest, rest, down, down, rest]
            animation.keyTimes = [0, start, start + Style.keyTravel, up, end].map { NSNumber(value: $0 / end) }
            animation.timingFunctions = Array(repeating: Style.easeOut, count: 4)
            animation.duration = end
            return animation
        }
        for view in [top, pressedTop] {
            view.layer?.add(animation("transform.translation.y", down: -Style.keyDepth, up: 0), forKey: "move")
        }
        pressedTop.layer?.add(animation("opacity", down: 1, up: 0), forKey: "colour")
    }

    private final class Top: NSView {
        private let key: NSAttributedString
        private let isPressed: Bool

        init(_ key: String, isPressed: Bool) {
            self.isPressed = isPressed
            self.key = NSAttributedString(string: key, attributes: [
                .font: Style.keyFont, .foregroundColor: isPressed ? Style.pressedKeyText : Style.text,
            ])
            let width = max(Style.keySide, ceil(self.key.size().width) + 2 * Style.keyPadding)
            super.init(frame: CGRect(x: 0, y: 0, width: width, height: Style.keySide))
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func draw(_ dirtyRect: NSRect) {
            let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: Style.keyRadius, yRadius: Style.keyRadius)
            (isPressed ? Style.pressedKey : Style.key).setFill()
            shape.fill()
            if !isPressed {
                Style.line.setStroke()
                shape.stroke()
            }
            let size = key.size()
            key.draw(at: CGPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2))
        }
    }
}

/// Takes Return. macOS turns a tinted button grey, and its text unreadable, while another app is in front.
final class MainButton: NSButton {
    init(_ title: String) {
        super.init(frame: .zero)
        isBordered = false
        keyEquivalent = "\r"
        attributedTitle = NSAttributedString(string: title, attributes: [
            .font: Style.buttonFont, .foregroundColor: Style.mainButtonText,
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize {
        CGSize(width: ceil(attributedTitle.size().width) + 2 * Style.buttonPadding, height: Style.buttonHeight)
    }

    private var shape: NSBezierPath {
        NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2)
    }

    override func draw(_ dirtyRect: NSRect) {
        (isHighlighted ? Style.mainButton.withSystemEffect(.pressed) : Style.mainButton).setFill()
        shape.fill()
        super.draw(dirtyRect)
    }

    override func drawFocusRingMask() { shape.fill() }
}

/// The copied picture, laid down at an angle.
final class CopiedPictureView: NSView {
    /// Two copies, because a layer has one shadow: a soft one, and a tight one that is the outline.
    /// Both follow the clear corners of a window.
    private let picture = CALayer()
    private let shaded = CALayer()
    private let outlined = CALayer()
    private let fullSize: CGSize

    init(_ copied: CopiedPicture) {
        fullSize = copied.size
        let scale = min(1, Style.picture.width / fullSize.width, Style.picture.height / fullSize.height)
        picture.bounds.size = CGSize(width: max(1, fullSize.width * scale), height: max(1, fullSize.height * scale))
        super.init(frame: .zero)
        wantsLayer = true
        // Over the text below it while it is still large.
        layer?.zPosition = 1
        for copy in [shaded, outlined] {
            copy.frame = picture.bounds
            copy.contents = copied.image
            copy.minificationFilter = .trilinear
            copy.allowsEdgeAntialiasing = true
            picture.addSublayer(copy)
        }
        shaded.shadowRadius = Style.pictureShadowRadius
        shaded.shadowOpacity = Style.pictureShadowOpacity
        shaded.shadowOffset = CGSize(width: 0, height: -Style.pictureShadowRadius / 2)
        outlined.shadowRadius = 0.5
        outlined.shadowOpacity = Style.pictureOutlineOpacity
        outlined.shadowOffset = .zero
        picture.transform = CATransform3DMakeRotation(Style.pictureTilt, 0, 0, 1)
        layer?.addSublayer(picture)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(Style.pictureLabel)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize {
        CGSize(width: NSView.noIntrinsicMetric, height: ceil(picture.frame.height))
    }

    override func layout() {
        super.layout()
        withoutAnimation { picture.position = CGPoint(x: bounds.midX, y: bounds.midY) }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        effectiveAppearance.performAsCurrentDrawingAppearance {
            withoutAnimation {
                shaded.shadowColor = Style.pictureShadow.cgColor
                outlined.shadowColor = Style.text.cgColor
            }
        }
    }

    /// From the size it had, or the width of the window, down to its place.
    func settle() {
        guard let page = superview?.superview else { return }
        page.layoutSubtreeIfNeeded()
        let scale = max(1, min(Style.width, fullSize.width) / picture.bounds.width)
        let middle = convert(CGPoint(x: page.bounds.midX, y: page.bounds.midY), from: page)
        let start = CATransform3DScale(
            CATransform3DMakeTranslation(middle.x - bounds.midX, middle.y - bounds.midY, 0), scale, scale, 1
        )
        picture.add(.basic("transform", from: start, to: picture.transform, Style.pictureSettle, Style.easeInOut), forKey: "settle")
    }
}
