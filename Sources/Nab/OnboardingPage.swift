import AppKit

private typealias Style = OnboardingStyle

struct CopiedPicture {
    let image: CGImage
    /// In points.
    let size: CGSize
    /// Whether it shows the practice card.
    let listsKeys: Bool
}

/// One step of onboarding. As tall as its content.
final class OnboardingPage: NSView {
    enum Action { case allow, openSettings, chooseKeys, proceed, done }

    /// Nil on a page that is leaving, so its buttons do nothing.
    var onAction: ((Action) -> Void)?
    let title: String

    private static let contentWidth = Style.width - Style.insets.left - Style.insets.right
    private let stack = NSStackView()
    private var keycaps: Keycaps?
    private var pictureView: CopiedPictureView?
    private var actions: [NSButton: Action] = [:]

    init(_ step: Onboarding.Step, shortcut: Shortcut, isInMenuBar: Bool, picture: CopiedPicture? = nil) {
        title = Style.title(step, shortcut)
        super.init(frame: .zero)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 0
        addSubview(stack)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: Style.width),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: Style.insets.top),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Style.insets.left),
            stack.widthAnchor.constraint(equalToConstant: Self.contentWidth),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Style.insets.bottom),
        ])

        if step == .copied, let picture {
            let view = CopiedPictureView(picture)
            pictureView = view
            add(view, fillsWidth: true, after: Style.pictureMargin)
        }
        add(label(title, Style.titleFont, Style.text), after: Style.afterTitle)
        if let body = Style.body(step, shortcut, isInMenuBar: isInMenuBar, listsKeys: picture?.listsKeys ?? false) {
            add(label(body, Style.bodyFont, Style.quietText), after: Style.afterText)
        }
        switch step {
        case .welcome: add(button(Style.allow, .allow))
        case .waiting: add(button(Style.openSettings, .openSettings))
        case .confirm: add(button(Style.proceed, .proceed))
        case .clash:
            let row = NSStackView(views: [button(Style.chooseKeys, .chooseKeys), button(Style.proceed, .proceed, isDefault: false)])
            row.spacing = Style.betweenButtons
            add(row)
        case .card: addRows(shortcut)
        case .taken: add(button(Style.chooseKeys, .chooseKeys))
        case .copied: addEnd()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    // MARK: Content

    private func add(_ view: NSView, fillsWidth: Bool = false, after space: CGFloat = 0) {
        stack.addArrangedSubview(view)
        stack.setCustomSpacing(space, after: view)
        if fillsWidth { view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
    }

    // Return copies the picture here, so this page has no button to take it.
    private func addRows(_ shortcut: Shortcut) {
        let keys = Keycaps(shortcut.keys)
        keycaps = keys
        let column = max(Style.keyColumn, keys.intrinsicContentSize.width + 2 * Style.keyGap)
        for (lead, text) in [
            (keys, Style.freeze), (label(Style.click, Style.strongFont, Style.text), Style.pick), (Keycaps(["↩"]), Style.copy),
        ] {
            let row = NSView(), text = label(text, Style.bodyFont, Style.text, width: Self.contentWidth - column)
            for view in [lead, text] {
                view.translatesAutoresizingMaskIntoConstraints = false
                row.addSubview(view)
                view.centerYAnchor.constraint(equalTo: row.centerYAnchor).isActive = true
            }
            NSLayoutConstraint.activate([
                row.heightAnchor.constraint(equalToConstant: Style.rowHeight),
                lead.leadingAnchor.constraint(equalTo: row.leadingAnchor),
                text.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: column),
            ])
            add(row, fillsWidth: true)
            add(hairline(), fillsWidth: true)
        }
        stack.setCustomSpacing(Style.aroundNote, after: stack.arrangedSubviews.last!)
        add(label(Style.note, Style.bodyFont, Style.quietText))
    }

    private func addEnd() {
        let login = NSButton(checkboxWithTitle: Style.launchAtLogin, target: self, action: #selector(toggleLogin))
        login.allowsMixedState = true
        showLogin(in: login)
        let row = NSStackView()
        row.addView(login, in: .leading)
        row.addView(button(Style.done, .done), in: .trailing)
        add(row, fillsWidth: true)
    }

    private func label(_ text: String, _ font: NSFont, _ color: NSColor, width: CGFloat = contentWidth) -> NSTextField {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = Style.lineSpacing
        let label = NSTextField(wrappingLabelWithString: "")
        label.isSelectable = false
        label.attributedStringValue = NSAttributedString(
            string: text, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: paragraph]
        )
        label.preferredMaxLayoutWidth = balanced(label, within: width)
        label.widthAnchor.constraint(lessThanOrEqualToConstant: label.preferredMaxLayoutWidth).isActive = true
        return label
    }

    /// The smallest width that needs no extra line, so that no word is left alone on the last one.
    private func balanced(_ label: NSTextField, within width: CGFloat) -> CGFloat {
        func height(_ width: CGFloat) -> CGFloat {
            label.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        }
        let lowest = height(width)
        return stride(from: width, to: width / 2, by: -4).prefix { height($0) == lowest }.last ?? width
    }

    private func hairline() -> NSView {
        let line = NSBox()
        line.boxType = .custom
        line.borderWidth = 0
        line.fillColor = Style.line
        line.heightAnchor.constraint(equalToConstant: 1).isActive = true
        return line
    }

    private func button(_ title: String, _ action: Action, isDefault: Bool = true) -> NSButton {
        let button = isDefault ? MainButton(title) : NSButton(title: title, target: nil, action: nil)
        button.controlSize = .large
        button.target = self
        button.action = #selector(act)
        actions[button] = action
        return button
    }

    @objc private func act(_ button: NSButton) {
        if let action = actions[button] { onAction?(action) }
    }

    @objc private func toggleLogin(_ button: NSButton) {
        LoginItem.toggle()
        showLogin(in: button)
    }

    private func showLogin(in button: NSButton) {
        button.state = switch LoginItem.state {
        case .on: .on
        case .off: .off
        case .needsApproval: .mixed
        }
    }

    // MARK: Motion

    // Every view already is where it ends up, and animations only change how it gets there.
    // So one that is cut short, or left out, never leaves a wrong state.

    private static var isMotionReduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    func enter() {
        layer?.add(.basic("opacity", from: 0, to: 1, Style.fadeIn, Style.easeOut), forKey: "enter")
        guard !Self.isMotionReduced else { return }
        layer?.add(.basic("transform.translation.y", from: -Style.rise, to: 0, Style.fadeIn, Style.easeOut), forKey: "rise")
        pictureView?.settle()
    }

    /// Fades out and removes itself.
    func leave() {
        onAction = nil
        let opacity = layer?.presentation()?.opacity ?? 0
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in self?.removeFromSuperview() }
        layer?.opacity = 0
        layer?.add(.basic("opacity", from: opacity, to: 0, Style.fadeOut, Style.easeOut), forKey: "enter")
        CATransaction.commit()
    }

    func pressKeys() {
        if !Self.isMotionReduced { keycaps?.press() }
    }
}

extension CAAnimation {
    static func basic(
        _ key: String, from: Any, to: Any, _ duration: TimeInterval, _ timing: CAMediaTimingFunction
    ) -> CAAnimation {
        let animation = CABasicAnimation(keyPath: key)
        animation.fromValue = from
        animation.toValue = to
        animation.duration = duration
        animation.timingFunction = timing
        return animation
    }
}
