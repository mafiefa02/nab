import AppKit
import Carbon.HIToolbox

/// The pictures. Arrows, ⇧ and ⌘A select. The arrows are handled here, because AppKit's own skip pictures in uneven rows.
final class Grid: NSCollectionView {
    enum Command { case copy, look, delete, leave }

    var onCommand: (Command) -> Void = { _ in }
    /// The selection changed by key or by right click. The delegate hears about clicks.
    var onSelect: () -> Void = {}
    /// Where a selection with ⇧ started, and where it has come to.
    private var anchor: IndexPath?
    private var lead: IndexPath?

    override func keyDown(with event: NSEvent) {
        let plain = event.modifierFlags.isDisjoint(with: [.command, .option, .control])
        switch Int(event.keyCode) {
        case kVK_Return where plain, kVK_ANSI_KeypadEnter where plain: if !event.isARepeat { onCommand(.copy) }
        case kVK_Space where plain: if !event.isARepeat { onCommand(.look) }
        case kVK_Delete, kVK_ForwardDelete: if !event.isARepeat { onCommand(.delete) }
        case kVK_Escape: onCommand(.leave)
        case kVK_LeftArrow where plain: move(.left, extending: event.modifierFlags.contains(.shift))
        case kVK_RightArrow where plain: move(.right, extending: event.modifierFlags.contains(.shift))
        case kVK_UpArrow where plain: move(.up, extending: event.modifierFlags.contains(.shift))
        case kVK_DownArrow where plain: move(.down, extending: event.modifierFlags.contains(.shift))
        default: super.keyDown(with: event)
        }
    }

    private func move(_ direction: Rows.Direction, extending: Bool) {
        let paths = (0..<numberOfSections).flatMap { section in
            (0..<numberOfItems(inSection: section)).map { IndexPath(item: $0, section: section) }
        }
        guard let layout = collectionViewLayout as? GridLayout, let first = paths.first else { return }
        let selected = selectionIndexPaths
        // A click or a deletion may have changed the selection since the last key.
        let isForward = direction == .right || direction == .down
        let from = lead.flatMap { selected.contains($0) ? $0 : nil } ?? (isForward ? selected.max() : selected.min())
        guard let from, let index = paths.firstIndex(of: from) else { return go(to: [first], anchor: first, lead: first) }
        let to = paths[Rows.index(from: index, going: direction, in: layout.frames)]
        let start = extending ? anchor.flatMap { selected.contains($0) ? $0 : nil } ?? from : to
        go(to: Set(paths.filter { min(start, to) <= $0 && $0 <= max(start, to) }), anchor: start, lead: to)
    }

    private func go(to paths: Set<IndexPath>, anchor: IndexPath, lead: IndexPath) {
        self.anchor = anchor
        self.lead = lead
        selectionIndexPaths = paths
        show(lead)
        onSelect()
    }

    /// Scrolls to a picture, with room for the ring and for the heading that covers the top.
    func show(_ path: IndexPath) {
        guard let frame = collectionViewLayout?.layoutAttributesForItem(at: path)?.frame else { return }
        scrollToVisible(frame.insetBy(dx: 0, dy: -8).union(frame.offsetBy(dx: 0, dy: -GridLayout.heading)))
    }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        (anchor, lead) = (nil, nil)
        if event.clickCount == 2, indexPathForItem(at: convert(event.locationInWindow, from: nil)) != nil { onCommand(.look) }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let clicked = indexPathForItem(at: convert(event.locationInWindow, from: nil)) else { return nil }
        if !selectionIndexPaths.contains(clicked) {
            selectionIndexPaths = [clicked]
            onSelect()
        }
        return menu
    }
}

final class PictureItem: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("picture")
    private var loading: Task<Void, Never>?

    override func loadView() { view = PictureView() }

    override var isSelected: Bool {
        didSet { (view as? PictureView)?.isSelected = isSelected }
    }

    func show(_ shot: Shot, from shelf: Shelf) {
        guard let view = view as? PictureView else { return }
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.image)
        view.setAccessibilityLabel("Screenshot, \(shot.summary)")
        view.pixels = CGSize(width: shot.width, height: shot.height)
        loading = Task {
            let image = await shelf.thumbnail(of: shot)
            if !Task.isCancelled { view.image = image }
        }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        loading?.cancel()
        (view as? PictureView)?.image = nil
    }
}

/// One picture, whole and never enlarged, with a ring around its tile when it is selected.
final class PictureView: NSView {
    var pixels = CGSize.zero { didSet { needsLayout = true } }
    var image: CGImage? { didSet { withoutAnimation { picture.contents = image } } }
    var isSelected = false { didSet { needsDisplay = true } }

    /// Tinted when the picture leaves part of it empty, so that it does not look like a gap.
    private let tile = CALayer()
    private let picture = CALayer()
    private let ring = CALayer()

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        clipsToBounds = false
        picture.cornerRadius = 4
        picture.masksToBounds = true
        picture.minificationFilter = .trilinear
        // On the view's own layer, round corners would cut off the ring.
        tile.cornerRadius = 4
        ring.cornerRadius = 8
        ring.borderWidth = 3
        for part in [tile, picture, ring] { layer?.addSublayer(part) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        withoutAnimation {
            let isActive = window?.isKeyWindow == true
            ring.isHidden = !isSelected
            ring.borderColor = (isActive ? NSColor.controlAccentColor : .unemphasizedSelectedContentBackgroundColor).cgColor
            picture.borderWidth = 1 / (window?.backingScaleFactor ?? 2)
            picture.borderColor = NSColor.pictureEdge.cgColor
            tile.backgroundColor = NSColor.quaternarySystemFill.cgColor
        }
    }

    override func layout() {
        super.layout()
        withoutAnimation {
            ring.frame = bounds.insetBy(dx: -5, dy: -5)
            picture.frame = backingAlignedRect(
                CGRect(fitting: pixels, in: bounds, scale: window?.backingScaleFactor ?? 2), options: .alignAllEdgesNearest
            )
            tile.frame = bounds
            tile.isHidden = bounds.width - picture.frame.width <= 1 && bounds.height - picture.frame.height <= 1
        }
    }
}

final class DayHeading: NSView, NSCollectionViewElement {
    static let identifier = NSUserInterfaceItemIdentifier("day")
    private let label = NSTextField(labelWithString: "")

    func show(_ day: String) {
        label.stringValue = day
        needsLayout = true
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        label.font = .systemFont(ofSize: 12, weight: .semibold)
        label.textColor = .secondaryLabelColor
        addSubview(label)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor }

    override func layout() {
        super.layout()
        label.sizeToFit()
        label.setFrameOrigin(CGPoint(x: GridLayout.margin - 2, y: 2))
    }
}

/// The selected picture over the whole window.
final class LargeView: NSView {
    var onClick: () -> Void = {}
    private let picture = CALayer()
    private var shown: Shot?

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        picture.minificationFilter = .trilinear
        layer?.addSublayer(picture)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// The last picture stays until the next one is ready, so stepping through does not flash.
    func show(_ shot: Shot?, from shelf: Shelf) {
        guard shot != shown else { return }
        shown = shot
        guard let shot else { return withoutAnimation { picture.contents = nil } }
        setAccessibilityLabel("Screenshot, \(shot.summary)")
        let screen = window?.screen, longest = max(screen?.frame.width ?? 1440, screen?.frame.height ?? 900)
        let pixels = Int(longest * (screen?.backingScaleFactor ?? 2)), file = shelf.file(of: shot)
        Task {
            let image = await Thumbnail.load(file, longSide: pixels)
            guard shown == shot else { return }
            withoutAnimation {
                picture.contents = image
                place()
            }
        }
    }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        layer?.backgroundColor = NSColor.underPageBackgroundColor.cgColor
        withoutAnimation {
            picture.borderWidth = 1 / (window?.backingScaleFactor ?? 2)
            picture.borderColor = NSColor.pictureEdge.cgColor
        }
    }

    override func layout() {
        super.layout()
        withoutAnimation { place() }
    }

    private func place() {
        guard let shown else { return }
        picture.frame = backingAlignedRect(CGRect(
            fitting: CGSize(width: shown.width, height: shown.height), in: bounds.insetBy(dx: 20, dy: 20),
            scale: window?.backingScaleFactor ?? 2
        ), options: .alignAllEdgesNearest)
    }

    override func mouseDown(with event: NSEvent) { onClick() }
}

private extension NSColor {
    /// Shows where a picture ends when it has the colour of the window. Stronger in dark, where it is harder to see.
    static let pictureEdge = NSColor(name: nil) {
        let isDark = $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return NSColor(white: isDark ? 1 : 0, alpha: isDark ? 0.3 : 0.15)
    }
}

extension CGRect {
    /// Centred, whole, in its own shape, and never larger than its pixels allow.
    nonisolated init(fitting pixels: CGSize, in bounds: CGRect, scale: CGFloat) {
        guard pixels.width > 0, pixels.height > 0, bounds.width > 0, bounds.height > 0 else { self = .zero; return }
        let ratio = min(bounds.width / pixels.width, bounds.height / pixels.height, 1 / scale)
        let size = CGSize(width: max(1, pixels.width * ratio), height: max(1, pixels.height * ratio))
        self.init(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2, width: size.width, height: size.height)
    }
}

extension Shot {
    private static let dayFormat: DateFormatter = {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_GB")
        format.dateFormat = "EEEE d MMMM"
        return format
    }()

    var day: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(taken) { return "Today" }
        if calendar.isDateInYesterday(taken) { return "Yesterday" }
        return Self.dayFormat.string(from: taken)
    }

    var time: String { taken.formatted(date: .omitted, time: .shortened) }
    var summary: String { "\(day) at \(time), \(width) × \(height)" }
}
