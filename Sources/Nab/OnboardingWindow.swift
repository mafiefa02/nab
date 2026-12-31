import AppKit
import Carbon.HIToolbox

private typealias Style = OnboardingStyle

/// Leads a new user from the first launch to the first copied picture, in one small window.
final class OnboardingGuide: NSObject, NSWindowDelegate {
    private var onboarding = Onboarding(progress: savedProgress)
    /// Only while it is open.
    private var window: OnboardingWindow? { didSet { onOpenChange() } }
    private var ticks: Task<Void, Never>?
    private let otherApps = OtherApps()
    private var picture: CopiedPicture?
    /// The size of the practice card when the last capture ended, in points. Nil if it was not on show.
    private var cardSize: CGSize?
    private var hasPressedKeys = false
    private var avoidedSettings: CGRect?
    private let claimShortcut: () -> Bool
    private let warmUp: () -> Void
    private let onSettings: () -> Void
    private let onOpenChange: () -> Void

    /// `claimShortcut` returns whether the shortcut is ours. `warmUp` makes a first capture.
    init(
        claimShortcut: @escaping () -> Bool, warmUp: @escaping () -> Void,
        onSettings: @escaping () -> Void, onOpenChange: @escaping () -> Void
    ) {
        self.claimShortcut = claimShortcut
        self.warmUp = warmUp
        self.onSettings = onSettings
        self.onOpenChange = onOpenChange
    }

    private static var savedProgress: Onboarding.Progress {
        get { UserDefaults.standard.string(forKey: "onboarding").flatMap(Onboarding.Progress.init) ?? .new }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "onboarding") }
    }

    var isUnfinished: Bool { onboarding.progress != .done }
    var isOpen: Bool { window != nil }

    func startIfNeeded() {
        if isUnfinished { open() }
    }

    func open() {
        Task { await present() }
    }

    func accessNeeded() {
        Task { await present(isRefused: true) }
    }

    func shortcutPressed() {
        // The controller ignores the shortcut while an alert is up, so no end would follow.
        guard NSApp.modalWindow == nil else { return }
        switch onboarding.step {
        case .card, .clash: otherApps.shortcutPressed()
        default: break
        }
    }

    func shortcutChanged() {
        onboarding.handle(.keysChanged)
        // Even at the same step, because the page may show the old keys.
        showPage()
    }

    func menuBarChanged() {
        if onboarding.step == .copied { showPage() }
    }

    func captureEnded() {
        otherApps.captureEnded()
        cardSize = onboarding.step == .card ? window?.frame.size : nil
        send(.captureEnded(alsoOpened: otherApps.name))
    }

    /// Comes right after `captureEnded`.
    func copied(_ png: Data) {
        if let window, let image = Thumbnail.decode(png) {
            let scale = window.backingScaleFactor
            let size = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
            picture = CopiedPicture(image: image, size: size, listsKeys: size == cardSize)
        }
        send(.copied(alsoOpened: otherApps.name))
    }

    // MARK: Steps

    private func send(_ event: Onboarding.Event) {
        let before = onboarding
        onboarding.handle(event)
        if onboarding.progress != before.progress { Self.savedProgress = onboarding.progress }
        let isNewPicture = if case .copied = event { onboarding.step == .copied } else { false }
        if onboarding.step != before.step || isNewPicture { showPage() }
    }

    private func showPage() {
        guard let window else { return }
        window.show(page(), animated: true)
        entered()
    }

    private func page() -> OnboardingPage {
        let page = OnboardingPage(onboarding.step, shortcut: .current, isInMenuBar: StatusItem.isWanted, picture: picture)
        page.onAction = { [weak self] in self?.perform($0) }
        return page
    }

    private func entered() {
        window?.level = onboarding.step == .waiting ? .floating : .normal
        guard onboarding.step == .card else { return }
        if !hasPressedKeys { window?.page?.pressKeys() }
        hasPressedKeys = true
        watchShortcut()
    }

    private func perform(_ action: OnboardingPage.Action) {
        switch action {
        case .allow:
            ScreenAccess.request()
            // macOS shows its alert only once, so after that the user needs the way to the list.
            if onboarding.progress != .new { ScreenAccess.openSettings() }
            send(.asked)
        case .openSettings: ScreenAccess.openSettings()
        case .chooseKeys: onSettings()
        case .proceed: send(.continued)
        case .done: window?.performClose(nil)
        }
    }

    // MARK: Window

    private func present(isRefused: Bool = false) async {
        if window == nil {
            let access = await ScreenAccess.check()
            if window == nil { send(.opened(access: access)) }
        }
        if isRefused { send(.accessRefused) }
        if window == nil {
            let window = OnboardingWindow()
            self.window = window
            window.delegate = self
            window.show(page(), animated: false)
            entered()
            ticks = Task {
                while !Task.isCancelled {
                    await tick()
                    try? await Task.sleep(for: .seconds(1))
                }
            }
        }
        bringForward()
    }

    private func bringForward() {
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        send(.closed)
        return true
    }

    func windowWillClose(_ notification: Notification) {
        ticks?.cancel()
        otherApps.stop()
        (window, picture, avoidedSettings) = (nil, nil, nil)
    }

    // MARK: Every second

    private func tick() async {
        switch onboarding.step {
        case .waiting:
            avoidSettings()
            guard await ScreenAccess.check(), !Task.isCancelled, onboarding.step == .waiting else { return }
            send(.accessGranted)
            bringForward()
            // Now, so that the second alert of macOS does not interrupt the first try.
            warmUp()
        case .card, .taken: watchShortcut()
        case .welcome, .confirm, .clash, .copied: break
        }
    }

    private func watchShortcut() {
        // Settings lets go of the shortcut while it records new keys, so it must not be taken back then.
        guard NSApp.keyWindow == nil || NSApp.keyWindow === window else { return }
        send(claimShortcut() ? .shortcutFree : .shortcutTaken)
    }

    /// Keeps the list in System Settings in view. Once per place, so the user can still put our window over it.
    private func avoidSettings() {
        let settings = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences").first
        guard let window, let settings, let primary = NSScreen.screens.first,
              let found = OtherApps.onScreen().first(where: { $0.owner == settings.processIdentifier && $0.layer == 0 })
        else { return }
        let frame = WindowStack.appKitFrame(found.frame, primaryHeight: primary.frame.height)
        guard frame != avoidedSettings else { return }
        avoidedSettings = frame
        let display = NSScreen.screens.map(\.frame).display(at: CGPoint(x: frame.midX, y: frame.midY))
        guard let screen = NSScreen.screens.first(where: { $0.frame == display }) else { return }
        window.move(to: window.goal.beside(frame, in: screen.visibleFrame, gap: Style.gapToSettings))
    }
}

final class OnboardingWindow: NSWindow {
    private(set) var page: OnboardingPage?
    private var leaving: OnboardingPage?
    private var destination: CGRect?
    private var moves = 0

    /// Where it is, or where it is moving to.
    var goal: CGRect { destination ?? frame }

    init() {
        super.init(
            contentRect: .zero, styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false
        )
        title = Style.windowTitle
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        standardWindowButton(.miniaturizeButton)?.isHidden = true
        standardWindowButton(.zoomButton)?.isHidden = true
        isReleasedWhenClosed = false
        backgroundColor = Style.background
        contentView = NSView()
        contentView?.wantsLayer = true
    }

    func show(_ page: OnboardingPage, animated: Bool) {
        guard let contentView else { return }
        leaving?.removeFromSuperview()
        leaving = self.page
        leaving?.leave()
        self.page = page
        contentView.addSubview(page)
        NSLayoutConstraint.activate([
            page.topAnchor.constraint(equalTo: contentView.topAnchor),
            page.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
        ])
        let size = CGSize(width: Style.width, height: ceil(page.fittingSize.height))
        guard animated else { return setFrame(centred(size), display: true) }

        var frame = CGRect(x: goal.minX, y: goal.maxY - size.height, width: size.width, height: size.height)
        if let screen { frame.origin.y = max(frame.minY, screen.visibleFrame.minY) }
        move(to: frame)
        page.enter()
        NSAccessibility.post(element: self, notification: .announcementRequested, userInfo: [
            .announcement: page.title, .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }

    func move(to frame: CGRect) {
        guard frame != goal else { return }
        moves += 1
        let move = moves
        destination = frame
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : Style.windowMove
            context.timingFunction = Style.easeInOut
            animator().setFrame(frame, display: true)
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                // An interrupted move ends too, but by then there is a newer one.
                if self?.moves == move { self?.destination = nil }
            }
        }
    }

    private func centred(_ size: CGSize) -> CGRect {
        let display = NSScreen.screens.map(\.frame).display(at: NSEvent.mouseLocation)
        let area = NSScreen.screens.first { $0.frame == display }?.visibleFrame ?? .zero
        return CGRect(
            x: (area.midX - size.width / 2).rounded(), y: (area.midY - size.height / 2).rounded(),
            width: size.width, height: size.height
        )
    }

    // MARK: Keys

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown {
            // The Return that copies the picture may still be held, and would press Done.
            if event.isARepeat { return }
            if Int(event.keyCode) == kVK_Escape { return performClose(nil) }
        }
        super.sendEvent(event)
    }
}
