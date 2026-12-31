import AppKit

/// Past screenshots, newest first. Everything in it works by keyboard alone.
/// Made for each opening and let go on closing, so that Nab stays small while it waits.
final class ScreenshotsWindow: NSObject, NSWindowDelegate {
    private let shelf: Shelf
    private let onCopied: () -> Void
    private let onSettings: () -> Void
    private let onClose: (Task<Void, Never>) -> Void

    private let grid = Grid()
    private let scroll = NSScrollView()
    private let layout = GridLayout()
    private let large = LargeView()
    private let empty = EmptyView()
    private let notice = Notice()
    private var window: NSWindow?
    private var refreshing: Task<Void, Never>?
    private var midnight: Task<Void, Never>?
    private var isLoaded = false
    private var keep = Keep.chosen

    private var days: [[Shot]] = []
    /// Out of sight, but only deleted for good when the window closes, so that ⌘Z can bring them back.
    private var removed: Set<Shot> = []

    /// `onClose` gets the work that deletes the removed pictures. Nab must not quit before it is done.
    init(
        shelf: Shelf, onCopied: @escaping () -> Void, onSettings: @escaping () -> Void,
        onClose: @escaping (Task<Void, Never>) -> Void
    ) {
        self.shelf = shelf
        self.onCopied = onCopied
        self.onSettings = onSettings
        self.onClose = onClose
        super.init()

        grid.collectionViewLayout = layout
        grid.dataSource = self
        grid.delegate = self
        grid.isSelectable = true
        grid.allowsMultipleSelection = true
        grid.allowsEmptySelection = true
        grid.backgroundColors = [.clear]
        grid.setAccessibilityLabel("Screenshots")
        grid.register(PictureItem.self, forItemWithIdentifier: PictureItem.identifier)
        grid.register(
            DayHeading.self, forSupplementaryViewOfKind: NSCollectionView.elementKindSectionHeader,
            withIdentifier: DayHeading.identifier
        )
        grid.onCommand = { [weak self] in self?.run($0) }
        grid.onSelect = { [weak self] in self?.showSelection() }
        grid.menu = contextMenu()
        large.onClick = { [weak self] in self?.look(false) }
        scroll.documentView = grid
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
    }

    func show() {
        if window == nil {
            window = makeWindow()
            refresh()
            midnight = Task { [weak self] in
                for await _ in NotificationCenter.default.notifications(named: .NSCalendarDayChanged).map({ _ in }) { self?.renameDays() }
            }
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    /// Reads the shelf again. Does nothing while the window is closed.
    func refresh() {
        guard window != nil else { return }
        refreshing?.cancel()
        refreshing = Task {
            let shots = await shelf.shots(), trouble = await shelf.trouble(), keep = await shelf.keep
            guard !Task.isCancelled else { return }
            isLoaded = true
            notice.show(trouble)
            self.keep = keep
            update(shots.filter { !removed.contains($0) }, selecting: selected)
        }
    }

    /// Deletes for good what was removed. Also needed before Nab quits.
    func deleteRemoved() async {
        guard !removed.isEmpty else { return }
        let shots = Array(removed)
        removed = []
        do {
            try await shelf.delete(shots)
        } catch {
            Alerts.show("Could not delete every screenshot", error.localizedDescription)
        }
    }

    // MARK: Content

    private var shots: [Shot] { days.flatMap(\.self) }
    private var selected: Set<Shot> { Set(grid.selectionIndexPaths.compactMap(shot)) }

    private func shot(at path: IndexPath) -> Shot? {
        guard days.indices.contains(path.section), days[path.section].indices.contains(path.item) else { return nil }
        return days[path.section][path.item]
    }

    private func path(of shot: Shot) -> IndexPath? {
        for (section, day) in days.enumerated() {
            if let item = day.firstIndex(of: shot) { return IndexPath(item: item, section: section) }
        }
        return nil
    }

    private func update(_ new: [Shot], selecting wanted: Set<Shot>) {
        let before = selected
        if new != shots {
            days = Dictionary(grouping: new) { Calendar.current.startOfDay(for: $0.taken) }.sorted { $0.key > $1.key }.map(\.value)
            // A picture too small to fill its row gets only the width it needs.
            let normal = Rows.height * (window?.backingScaleFactor ?? 2)
            layout.days = days.map { $0.map { CGFloat($0.width) / max(CGFloat($0.height), normal) } }
            grid.reloadData()
        }
        var paths = Set(wanted.compactMap(path))
        if paths.isEmpty, let first = new.first.flatMap(path) { paths = [first] }
        grid.selectionIndexPaths = paths
        // A refresh keeps the selection, so it must not scroll away from what the user is looking at.
        if wanted != before, let path = paths.min() {
            grid.layoutSubtreeIfNeeded()
            grid.show(path)
        }
        empty.isHidden = !new.isEmpty
        empty.show(keep, canUndo: !removed.isEmpty)
        if new.isEmpty { look(false) }
        showSelection()
    }

    /// "Today" becomes "Yesterday".
    private func renameDays() {
        let shots = shots, selected = selected
        days = []
        update(shots, selecting: selected)
    }

    private func showSelection() {
        let selected = selected, count = shots.count
        window?.subtitle = if let shot = selected.first, selected.count == 1 {
            shot.summary
        } else if selected.count > 1 {
            "\(selected.count) of \(count) selected"
        } else {
            count == 0 ? "" : count == 1 ? "1 screenshot" : "\(count) screenshots"
        }
        if !large.isHidden { look(selected.count == 1) }
        window?.toolbar?.validateVisibleItems()
    }

    // MARK: Commands

    private func run(_ command: Grid.Command) {
        switch command {
        case .copy: copy(nil)
        case .look: look(large.isHidden)
        case .delete: delete(nil)
        case .leave: if large.isHidden { window?.performClose(nil) } else { look(false) }
        }
    }

    private func look(_ isLarge: Bool) {
        guard !isLarge || selected.count == 1 else { return NSSound.beep() }
        large.isHidden = !isLarge
        large.show(isLarge ? selected.first : nil, from: shelf)
    }

    @objc func copy(_ sender: Any?) {
        guard selected.count == 1, let shot = selected.first else { return NSSound.beep() }
        do {
            try Clipboard.write(Data(contentsOf: shelf.file(of: shot)))
            window?.close()
            onCopied()
        } catch {
            Alerts.show("Could not copy the screenshot", error is Clipboard.WriteFailed ? "Try again." : error.localizedDescription)
            refresh()
        }
    }

    @objc func delete(_ sender: Any?) {
        let gone = selected, before = shots
        guard !gone.isEmpty, let index = before.firstIndex(where: gone.contains) else { return NSSound.beep() }
        removed.formUnion(gone)
        window?.undoManager?.registerUndo(withTarget: self) { $0.bringBack(gone) }
        window?.undoManager?.setActionName("Delete")
        let left = before.filter { !gone.contains($0) }
        update(left, selecting: left.isEmpty ? [] : [left[min(index, left.count - 1)]])
    }

    private func bringBack(_ gone: Set<Shot>) {
        removed.subtract(gone)
        let all = Set(shots).union(gone)
        update(all.sorted { Shot.isOlder($1, $0) }, selecting: gone)
        refresh()
    }

    @objc private func lookFromMenu() { look(true) }
    @objc private func settings() { onSettings() }

    // MARK: Window

    private func makeWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 820, height: 560),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: true
        )
        window.title = "Screenshots"
        window.minSize = CGSize(width: 420, height: 320)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.delegate = self
        window.center()
        window.setFrameAutosaveName("Screenshots")

        let toolbar = NSToolbar(identifier: "Screenshots")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        window.toolbar = toolbar

        let pictures = Backdrop()
        pictures.wantsLayer = true
        for view in [scroll, empty, large] {
            view.frame = pictures.bounds
            view.autoresizingMask = [.width, .height]
            pictures.addSubview(view)
        }
        large.isHidden = true
        empty.isHidden = true
        let stack = NSStackView(views: [notice, pictures])
        stack.orientation = .vertical
        stack.spacing = 0
        for view in [notice, pictures] { view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
        window.contentView = stack
        window.initialFirstResponder = grid
        return window
    }

    func windowDidBecomeKey(_ notification: Notification) {
        if isLoaded { refresh() }
        redrawRings()
    }

    func windowDidResignKey(_ notification: Notification) { redrawRings() }

    private func redrawRings() {
        for item in grid.visibleItems() { item.view.needsDisplay = true }
    }

    func windowWillClose(_ notification: Notification) {
        refreshing?.cancel()
        midnight?.cancel()
        window?.undoManager?.removeAllActions(withTarget: self)
        large.show(nil, from: shelf)
        window = nil
        onClose(Task { await deleteRemoved() })
    }
}

extension ScreenshotsWindow: NSCollectionViewDataSource, NSCollectionViewDelegate {
    func numberOfSections(in collectionView: NSCollectionView) -> Int { days.count }
    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int { days[section].count }

    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt path: IndexPath) -> NSCollectionViewItem {
        let item = collectionView.makeItem(withIdentifier: PictureItem.identifier, for: path)
        if let shot = shot(at: path) { (item as? PictureItem)?.show(shot, from: shelf) }
        return item
    }

    func collectionView(
        _ collectionView: NSCollectionView, viewForSupplementaryElementOfKind kind: NSCollectionView.SupplementaryElementKind,
        at path: IndexPath
    ) -> NSView {
        let view = collectionView.makeSupplementaryView(ofKind: kind, withIdentifier: DayHeading.identifier, for: path)
        (view as? DayHeading)?.show(shot(at: path)?.day ?? "")
        return view
    }

    func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt paths: Set<IndexPath>) { showSelection() }
    func collectionView(_ collectionView: NSCollectionView, didDeselectItemsAt paths: Set<IndexPath>) { showSelection() }
}

extension ScreenshotsWindow: NSToolbarDelegate, NSToolbarItemValidation, NSMenuItemValidation {
    private static let buttons: [(id: String, label: String, key: String, symbol: String, action: Selector)] = [
        ("copy", "Copy", "↩", "doc.on.doc", #selector(copy(_:))),
        ("delete", "Delete", "⌫", "trash", #selector(delete(_:))),
        ("settings", "Settings", "⌘,", "gearshape", #selector(settings)),
    ]

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.flexibleSpace] + Self.buttons.map { .init($0.id) }
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { toolbarDefaultItemIdentifiers(toolbar) }

    func toolbar(
        _ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        guard let button = Self.buttons.first(where: { $0.id == id.rawValue }) else { return nil }
        let item = NSToolbarItem(itemIdentifier: id)
        item.image = NSImage(systemSymbolName: button.symbol, accessibilityDescription: button.label)
        item.label = button.label
        item.toolTip = "\(button.label)  \(button.key)"
        item.isBordered = true
        item.target = self
        item.action = button.action
        return item
    }

    func validateToolbarItem(_ item: NSToolbarItem) -> Bool { allows(item.action) }
    func validateMenuItem(_ item: NSMenuItem) -> Bool { allows(item.action) }

    private func allows(_ action: Selector?) -> Bool {
        switch action {
        case #selector(copy(_:)), #selector(lookFromMenu): selected.count == 1
        case #selector(delete(_:)): !selected.isEmpty
        default: true
        }
    }

    private func contextMenu() -> NSMenu {
        let menu = NSMenu()
        menu.items = [
            NSMenuItem(title: "Copy", action: #selector(copy(_:)), keyEquivalent: ""),
            NSMenuItem(title: "Show Large", action: #selector(lookFromMenu), keyEquivalent: ""),
            NSMenuItem(title: "Delete", action: #selector(delete(_:)), keyEquivalent: ""),
        ]
        for item in menu.items { item.target = self }
        return menu
    }
}

/// The same plain colour as the headings, so they do not show as bands while macOS tints the window.
private final class Backdrop: NSView {
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor }
}

/// What the window says when there is nothing to show.
private final class EmptyView: NSView {
    private let title = NSTextField(labelWithString: "")
    private let text = NSTextField(wrappingLabelWithString: "")

    init() {
        super.init(frame: .zero)
        let mark = NSImageView(image: Brand.mark(side: 76))
        mark.setAccessibilityElement(false)
        title.font = Brand.heading
        text.textColor = .secondaryLabelColor
        text.alignment = .center
        text.isSelectable = false
        let stack = NSStackView(views: [mark, title, text])
        stack.orientation = .vertical
        stack.spacing = 4
        stack.setCustomSpacing(12, after: mark)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -40),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ keep: Keep, canUndo: Bool) {
        (title.stringValue, text.stringValue) = if canUndo {
            ("No screenshots left", "Press ⌘Z to bring back what you deleted. Closing this window deletes it for good.")
        } else if keep == .nothing {
            ("Screenshots are not kept", "Open Settings (⌘,) to choose how long to keep them.")
        } else {
            ("No screenshots", "Press \(Shortcut.current.label) to take one. It shows up here once you copy it.")
        }
    }
}

/// A line above the pictures, for when new ones are not being saved.
private final class Notice: NSView {
    private let label = NSTextField(wrappingLabelWithString: "")

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        isHidden = true
        label.isSelectable = false
        label.font = .systemFont(ofSize: 12)
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: GridLayout.margin),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -GridLayout.margin),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 7),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -7),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ trouble: Shelf.Trouble?) {
        isHidden = trouble == nil
        label.stringValue = switch trouble {
        case .diskFull: "New screenshots are not being saved, because less than 1 GB is free on your disk. Copying still works."
        case .failed(let reason): "The last screenshot was copied but not saved. \(reason)"
        case nil: ""
        }
    }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = NSColor.systemYellow.withAlphaComponent(0.16).cgColor }
}
