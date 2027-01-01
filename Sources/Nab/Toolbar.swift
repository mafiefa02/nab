import AppKit

nonisolated enum ToolbarPlacement {
    static let gap: CGFloat = 10
    static let margin: CGFloat = 8

    /// Under the target, else above it, else inside its bottom edge. Always fully inside `bounds`.
    static func origin(for size: CGSize, target: CGRect, in bounds: CGRect) -> CGPoint {
        let below = target.minY - gap - size.height
        let above = target.maxY + gap
        let y = if below >= bounds.minY + margin {
            below
        } else if above + size.height <= bounds.maxY - margin {
            above
        } else {
            target.minY + margin
        }
        let room = bounds.insetBy(dx: margin, dy: margin)
        return CGPoint(
            x: min(max(target.midX - size.width / 2, room.minX), room.maxX - size.width).rounded(),
            y: min(max(y, room.minY), room.maxY - size.height).rounded()
        )
    }
}

final class Toolbar: NSView {
    private var tools: [Tool: ToolbarButton] = [:]
    private let colourButton: ToolbarButton
    private let outlineButton: ToolbarButton
    // AppKit shows no tooltips for an app that is not active.
    private let hint: Label

    init(
        scale: CGFloat, onTool: @escaping (Tool) -> Void, onColour: @escaping () -> Void,
        onOutline: @escaping () -> Void, onCopy: @escaping () -> Void
    ) {
        colourButton = ToolbarButton(label: "Colour", key: "C", action: onColour)
        outlineButton = ToolbarButton(label: "Outline", key: "O", action: onOutline)
        outlineButton.image = NSImage(systemSymbolName: "pencil.and.outline", accessibilityDescription: "Outline")
        hint = Label(scale: scale)
        let copy = ToolbarButton(label: "Copy", key: "↩", action: onCopy)
        copy.setTitle("Copy", symbol: "return")
        super.init(frame: .zero)

        wantsLayer = true
        layer?.backgroundColor = NSColor.panel.cgColor
        layer?.cornerRadius = 10
        layer?.borderWidth = 0.5
        layer?.borderColor = NSColor.white.withAlphaComponent(0.16).cgColor
        setAccessibilityRole(.toolbar)
        setAccessibilityLabel("Markup")

        let padding: CGFloat = 4
        let height: CGFloat = 30
        var x = padding
        func add(_ button: ToolbarButton, width: CGFloat) {
            button.frame = CGRect(x: x, y: padding, width: width, height: height)
            button.onHover = { [weak self] in self?.showHint($0) }
            addSubview(button)
            x += width + 1
        }
        func addSeparator() {
            let line = NSView(frame: CGRect(x: x + 4, y: padding + 6, width: 1, height: 18))
            line.wantsLayer = true
            line.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.18).cgColor
            addSubview(line)
            x += 10
        }

        for (index, tool) in Tool.allCases.enumerated() {
            let button = ToolbarButton(label: tool.label, key: "\(index + 1)") { onTool(tool) }
            button.image = NSImage(systemSymbolName: tool.symbol, accessibilityDescription: tool.label)
            tools[tool] = button
            add(button, width: 34)
        }
        addSeparator()
        add(colourButton, width: 34)
        add(outlineButton, width: 34)
        addSeparator()
        add(copy, width: ceil(copy.attributedTitle.size().width) + 20)
        hint.layer.isHidden = true
        layer?.addSublayer(hint.layer)
        clipsToBounds = false // the hint and the shadow sit outside
        setFrameSize(CGSize(width: x - 1 + padding, height: height + 2 * padding))

        let shadow = NSShadow()
        shadow.shadowColor = .black.withAlphaComponent(0.32)
        shadow.shadowBlurRadius = 12
        shadow.shadowOffset = CGSize(width: 0, height: -8)
        self.shadow = shadow
        layer?.shadowPath = CGPath(roundedRect: bounds, cornerWidth: 10, cornerHeight: 10, transform: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ tool: Tool, _ style: MarkStyle) {
        for (key, button) in tools { button.isChosen = key == tool }
        colourButton.image = NSImage(size: CGSize(width: 16, height: 16), flipped: false) { bounds in
            let dot = NSBezierPath(ovalIn: bounds.insetBy(dx: 1.5, dy: 1.5))
            NSColor(cgColor: style.colour.cgColor)?.setFill()
            dot.fill()
            NSColor.white.withAlphaComponent(0.55).setStroke()
            dot.lineWidth = 1.5
            dot.stroke()
            return true
        }
        colourButton.setAccessibilityValue(style.colour.rawValue)
        outlineButton.isChosen = style.outlined
        outlineButton.setAccessibilityValue(style.outlined ? "on" : "off")
    }

    private func showHint(_ button: ToolbarButton?) {
        withoutAnimation {
            hint.layer.isHidden = button == nil
            guard let button else { return }
            hint.show(button.hint) { size in
                let below = -size.height - 6
                let fitsBelow = frame.minY + below >= 0
                return CGPoint(x: button.frame.midX - size.width / 2, y: fitsBelow ? below : bounds.maxY + 6)
            }
        }
    }

    /// Presses the button at a point in the superview. Returns false when the point is outside the toolbar.
    func press(at point: CGPoint) -> Bool {
        guard frame.contains(point) else { return false }
        (hitTest(point) as? ToolbarButton)?.performClick(nil)
        return true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // The gaps between buttons belong to the toolbar, not to the picture under it.
        super.hitTest(point) ?? (frame.contains(point) ? self : nil)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}
    override func rightMouseDown(with event: NSEvent) {}
}

private extension Tool {
    var label: String { rawValue.capitalized }

    var symbol: String {
        switch self {
        case .text: "textformat"
        case .arrow: "arrow.up.right"
        case .box: "rectangle"
        case .blur: "mosaic"
        }
    }
}

private final class ToolbarButton: NSButton {
    let hint: String
    var onHover: (ToolbarButton?) -> Void = { _ in }
    private let onPress: () -> Void
    private var isHovered = false {
        didSet {
            paint()
            onHover(isHovered ? self : nil)
        }
    }
    var isChosen = false {
        didSet {
            paint()
            setAccessibilityValue(isChosen ? "selected" : nil)
        }
    }

    init(label: String, key: String, action: @escaping () -> Void) {
        onPress = action
        hint = "\(label)  \(key)"
        super.init(frame: .zero)
        title = ""
        imagePosition = .imageOnly
        symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
        contentTintColor = NSColor(white: 0.93, alpha: 1)
        isBordered = false
        refusesFirstResponder = true
        focusRingType = .none
        wantsLayer = true
        layer?.cornerRadius = 6
        setAccessibilityLabel(label)
        target = self
        self.action = #selector(pressed)
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited], owner: self
        ))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func setTitle(_ text: String, symbol: String) {
        let color = NSColor(white: 0.93, alpha: 1)
        let title = NSMutableAttributedString(string: text + "  ", attributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: color,
        ])
        let configuration = NSImage.SymbolConfiguration(pointSize: 10, weight: .medium)
            .applying(.init(paletteColors: [NSColor(white: 0.64, alpha: 1)]))
        if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration) {
            let attachment = NSTextAttachment()
            attachment.image = image
            title.append(NSAttributedString(attachment: attachment))
        }
        imagePosition = .noImage
        attributedTitle = title
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    private func paint() {
        let alpha = isChosen ? 0.2 : isHovered ? 0.1 : 0
        withoutAnimation { layer?.backgroundColor = NSColor.white.withAlphaComponent(alpha).cgColor }
    }

    @objc private func pressed() { onPress() }
}
