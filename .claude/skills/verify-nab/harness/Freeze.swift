import AppKit
import Carbon.HIToolbox
import ScreenCaptureKit

/// Counts up 40 times a second and remembers when each number was drawn, so a picture tells when it was taken.
/// It has its own thread, because the harness blocks the main one while it compares pictures.
nonisolated final class Ticker: @unchecked Sendable {
    static let size = CGSize(width: 420, height: 268), cell = CGSize(width: 24, height: 20), strip = CGPoint(x: 18, y: 60)
    static let bits = 14

    private let lock = NSLock()
    private var times: [Double] = []
    private var faces: [(layer: CALayer, color: CGColor)] = []
    private var isStopped = false

    func add(_ layer: CALayer, _ color: CGColor) { lock.withLock { faces.append((layer, color)) } }
    func stop() { lock.withLock { isStopped = true } }
    func time(of tick: Int) -> Double? { lock.withLock { times.indices.contains(tick) ? times[tick] : nil } }

    func start(scale: CGFloat, space: CGColorSpace) {
        Thread.detachNewThread { [self] in
            while true {
                let (faces, tick, isStopped) = lock.withLock { (faces, times.count, isStopped) }
                if isStopped || tick >= 1 << Self.bits { return }
                autoreleasepool {
                    let images = faces.map { Self.draw(tick, $0.color, scale, space) }
                    CATransaction.begin()
                    CATransaction.setDisableActions(true)
                    for (face, image) in zip(faces, images) { face.layer.contents = image }
                    lock.withLock { times.append(CACurrentMediaTime()) }
                    CATransaction.commit()
                    CATransaction.flush()
                }
                usleep(25000)
            }
        }
    }

    /// The number in digits, and above it in bits with their opposites below them, after a white and a black cell.
    private static func draw(_ tick: Int, _ color: CGColor, _ scale: CGFloat, _ space: CGColorSpace) -> CGImage {
        let context = CGContext(
            data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.scaleBy(x: scale, y: scale)
        context.setFillColor(color)
        context.fill(CGRect(origin: .zero, size: size))
        for row in 0..<2 {
            for (column, isOn) in pattern(tick).enumerated() {
                context.setFillColor(isOn == (row == 0) ? .white : .black)
                context.fill(CGRect(
                    x: strip.x + CGFloat(column) * cell.width, y: size.height - strip.y - CGFloat(row + 1) * cell.height,
                    width: cell.width, height: cell.height
                ))
            }
        }
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: "\(tick)", attributes: [
            .font: CTFontCreateWithName("Menlo-Bold" as CFString, 110, nil), .init(kCTForegroundColorAttributeName as String): CGColor.white,
        ]))
        context.textPosition = CGPoint(x: strip.x, y: 50)
        CTLineDraw(line, context)
        return context.makeImage()!
    }

    private static func pattern(_ tick: Int) -> [Bool] { [true, false] + (0..<bits).map { tick >> $0 & 1 == 1 } }

    /// The number shown in a picture, dimmed or not. Nil when the cells cannot be read for sure.
    static func read(_ image: CGImage, face: CGPoint, scale: CGFloat) -> Int? {
        func light(_ column: Int, _ row: Int) -> Int? {
            let x = face.x + strip.x + (CGFloat(column) + 0.5) * cell.width, y = face.y + strip.y + (CGFloat(row) + 0.5) * cell.height
            guard let spot = image.cropping(to: CGRect(x: Int(x * scale), y: Int(y * scale), width: 1, height: 1)) else { return nil }
            var pixel = [UInt8](repeating: 0, count: 4)
            CGContext(
                data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: image.colorSpace!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!.draw(spot, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return Int(pixel[1])
        }
        guard let white = light(0, 0), let black = light(1, 0), white - black > 80 else { return nil }
        var tick = 0
        for column in 0..<bits + 2 {
            guard let top = light(column, 0), let bottom = light(column, 1) else { return nil }
            let isOn = top > bottom
            guard abs(top - bottom) > (white - black) * 3 / 4 else { return nil }
            if column >= 2, isOn { tick |= 1 << (column - 2) }
        }
        return tick
    }
}

/// A window whose picture tells the time. Mostly one colour, so that `saveCopy` knows it.
final class Clock {
    let window: NSWindow
    private let title: CGFloat

    init(_ name: String, _ frame: NSRect, _ color: NSColor, _ ticker: Ticker, borderless: Bool = false) {
        window = borderless ? backdrop(level: .normal, frame: frame) : testWindow(name, frame, color)
        let view = Fill(frame: NSRect(origin: .zero, size: frame.size))
        view.color = color
        let root = CALayer(), face = CALayer()
        root.backgroundColor = color.cgColor
        face.frame = CGRect(x: 0, y: frame.height - Ticker.size.height, width: Ticker.size.width, height: Ticker.size.height)
        root.addSublayer(face)
        view.layer = root
        view.wantsLayer = true
        window.contentView = view
        window.orderFrontRegardless()
        title = window.frame.height - frame.height
        ticker.add(face, color.cgColor)
    }

    var place: CGRect { frame(window) }
    var center: CGPoint { CGPoint(x: place.midX, y: place.midY) }

    /// The number this window shows in a picture of the screen.
    func read(_ screen: CGImage) -> Int? { Ticker.read(screen, face: CGPoint(x: place.minX, y: place.minY + title), scale: S) }
    /// The number in a copy of this window alone.
    func readCopy(_ copy: CGImage?) -> Int? { copy.flatMap { Ticker.read($0, face: CGPoint(x: 0, y: title), scale: S) } }
}

/// `grab` without asking for the window list each time, which is most of its cost.
private func quickGrab() async throws -> () async throws -> CGImage {
    let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    let filter = SCContentFilter(display: content.displays.first { $0.displayID == CGMainDisplayID() }!, excludingWindows: [])
    let settings = SCStreamConfiguration()
    settings.width = Int(W * S)
    settings.height = Int(H * S)
    settings.showsCursor = false
    return { try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: settings) }
}

/// Two clocks side by side. What is not highlighted is the still, so each tells how late the other is.
private func withClocks(_ body: (Ticker, Clock, Clock) async throws -> Void) async throws {
    let ticker = Ticker()
    let left = Clock("Left", NSRect(x: 120, y: H - 500, width: 420, height: 268), .systemTeal, ticker)
    let right = Clock("Right", NSRect(x: 620, y: H - 500, width: 420, height: 268), .systemIndigo, ticker)
    defer { ticker.stop(); left.window.orderOut(nil); right.window.orderOut(nil) }
    ticker.start(scale: S, space: CGDisplayCopyColorSpace(CGMainDisplayID()))
    pump(0.5)
    try await body(ticker, left, right)
}

private let clocksRegion = CGRect(x: 80, y: 170, width: 1000, height: 360)

private func since(_ start: Double, _ ticker: Ticker, _ tick: Int?) -> Int? {
    tick.flatMap(ticker.time).map { Int((($0 - start) * 1000).rounded()) }
}
private func text(_ ms: Int?) -> String { ms.map { String(format: "%+d ms", $0) } ?? "unreadable" }

/// Where macOS draws on top of every app, such as the dot it shows while the screen is being captured.
private func systemSpots() -> [CGRect] {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    return list.filter { $0[kCGWindowOwnerName as String] as? String == "Window Server" && $0[kCGWindowLayer as String] as? Int ?? 0 > 1000 }
        .compactMap { ($0[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } }
        .filter { $0.width < 100 && $0.height < 100 }
        .map(pixels)
}

/// Where two pictures of the screen differ, in points from its top left, and by how much at most.
private func changed(_ a: CGImage, _ b: CGImage, except spots: [CGRect] = []) -> String {
    let x = bytes(a), y = bytes(b)
    var box = CGRect.null, count = 0, most = 0
    for p in stride(from: 0, to: x.count, by: 4) {
        let by = (0..<3).map { abs(Int(x[p + $0]) - Int(y[p + $0])) }.max()!
        guard by > 0, !spots.contains(where: { $0.contains(CGPoint(x: p / 4 % a.width, y: p / 4 / a.width)) }) else { continue }
        count += 1
        most = max(most, by)
        box = box.union(CGRect(x: p / 4 % a.width, y: p / 4 / a.width, width: 1, height: 1))
    }
    return count == 0 ? "nothing" : "\(count) pixels by up to \(most), within \(box.applying(.init(scaleX: 1 / S, y: 1 / S)))"
}

func freeze() async throws {
    try await withClocks { ticker, left, right in
        /// How much later one picture was taken than another, in milliseconds.
        func gap(_ late: Int?, _ early: Int?) -> Int? {
            guard let late, let early, let a = ticker.time(of: late), let b = ticker.time(of: early) else { return nil }
            return Int(((a - b) * 1000).rounded())
        }
        /// A window's own picture cannot be taken in the very instant of the still, so 250 ms are allowed.
        func frozen(_ shown: Int?, _ still: Int?, _ what: String) {
            let late = gap(shown, still)
            check(late.map { abs($0) <= 250 } ?? false, "\(what) (\(text(late)) from the still)")
        }

        let menuBar = at(W / 2, 5)
        try move(menuBar.x, menuBar.y)
        try open()
        let first = try await grab()
        var spots = systemSpots()
        pump(3)
        let later = try await grab()
        spots += systemSpots()
        check(left.read(first) != nil && left.read(first) == right.read(first), "with nothing highlighted, both windows show one moment")
        let change = changed(first, later, except: spots)
        check(change == "nothing", "and after 3 s the screen has not changed (\(change), apart from macOS's own recording dot)")
        try key(kVK_Escape)
        closes("Escape cancels")

        try move(left.center.x, left.center.y)
        try open()
        pump(0.4)
        let hover = try await grab(), still = right.read(hover)
        frozen(left.read(hover), still, "the window under the pointer shows the still")
        pump(3)
        let waited = try await grab()
        check(left.read(waited) == left.read(hover) && right.read(waited) == still, "and does not change while the pointer rests")
        try move(right.center.x, right.center.y)
        pump(0.4)
        let other = try await grab()
        check(left.read(other) == still, "a window that is no longer highlighted shows the still again")
        frozen(right.read(other), still, "a window hovered 3 s later shows the still")
        try await save("freeze-hover-later", clocksRegion)
        try move(left.center.x, left.center.y)
        pump(0.4)
        frozen(left.read(try await grab()), still, "a window hovered for the second time shows the still")
        try await save("freeze-hover-again", clocksRegion)
        pump(1)
        try click(left.center.x, left.center.y)
        pump(0.4)
        frozen(left.read(try await grab()), still, "the editor shows the still")
        try await save("freeze-editor", clocksRegion)
        let window = try copied { try key(kVK_Return) }
        frozen(left.readCopy(window), still, "a copied window is the still")
        saveCopy("freeze-copied-window", window, of: left.window)

        let reference = try await grab()
        try move(left.center.x, left.center.y)
        try open()
        pump(2)
        let beforeArea = right.read(try await grab())
        let part = left.place.insetBy(dx: 4, dy: 4)
        try drag(part)
        let area = try copied { try key(kVK_Return) }
        let inArea = area.flatMap { Ticker.read($0, face: CGPoint(x: -4, y: left.place.height - Ticker.size.height - 4), scale: S) }
        frozen(inArea, beforeArea, "a copied area is the still")
        saveCopy("freeze-copied-area", area, of: part, reference: reference)

        // Shows the menu bar, so it is read in memory and never saved.
        try move(left.center.x, left.center.y)
        try open()
        pump(2)
        let beforeDisplay = right.read(try await grab())
        try key(kVK_Return, .maskShift)
        pump(0.2)
        let whole = try copied { try key(kVK_Return) }
        frozen(whole.flatMap(left.read), beforeDisplay, "the left window in a copied display is the still")
        frozen(whole.flatMap(right.read), beforeDisplay, "and so is the right one")
    }
}

/// All times count from the key press. A number drawn at +20 ms can reach the screen a frame or two later,
/// so a picture was taken at that time or later, never before.
func freezeTimes() async throws {
    try await withClocks { ticker, left, right in
        for round in 1...6 {
            try move(W / 2, 5)
            try open()
            let image = try await grab()
            note("capture \(round): still shows \(text(since(pressedAt, ticker, left.read(image)))), overlay seen at \(text(Int((overlayAt - pressedAt) * 1000)))")
            try key(kVK_Escape)
            closes("closed")
            pump(0.5)
        }
        let take = try await quickGrab()
        for round in 1...3 {
            try move(left.center.x, left.center.y)
            try open()
            note("pointer resting on the left window, round \(round), overlay seen at \(text(Int((overlayAt - pressedAt) * 1000)))")
            var last = ""
            while CACurrentMediaTime() - pressedAt < 1.5 {
                let asked = Int((CACurrentMediaTime() - pressedAt) * 1000)
                let image = try await take()
                let line = "left \(text(since(pressedAt, ticker, left.read(image)))), right \(text(since(pressedAt, ticker, right.read(image))))"
                if line != last { note("  seen from +\(asked) ms: \(line)") }
                last = line
            }
            try key(kVK_Escape)
            closes("closed")
            pump(0.5)
        }
    }
}

/// What moves while nothing is highlighted, and who is in front of the overlay then.
func freezeStill() async throws {
    try await withClocks { _, left, right in
        for round in 1...4 {
            try move(W / 2, round % 2 == 0 ? 300 : 5)
            if round % 2 == 0 { try move(W / 2, 5) }
            try open()
            var last = try await grab()
            for second in 1...4 {
                pump(1)
                let next = try await grab()
                note("round \(round), second \(second): changed \(changed(last, next))")
                last = next
            }
            let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
            for window in list.prefix(while: { $0[kCGWindowOwnerPID as String] as? pid_t != app?.processIdentifier }) {
                let bounds = (window[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }
                note("in front of the overlay: \(window[kCGWindowOwnerName as String] ?? "?"), level \(window[kCGWindowLayer as String] ?? "?"), \(bounds ?? .null)")
            }
            try key(kVK_Escape)
            closes("closed")
        }
    }
}

private func noteCapture(_ what: String, _ ticker: Ticker, _ clock: Clock) async throws {
    try open()
    let image = try await grab()
    note("\(what): still shows \(text(since(pressedAt, ticker, clock.read(image)))), overlay seen at \(text(Int((overlayAt - pressedAt) * 1000)))")
    try key(kVK_Escape)
    closes("closed")
}

func freezeAfterIdle() async throws {
    try await withClocks { ticker, left, _ in
        try move(W / 2, 5)
        for idle in [30.0, 1] {
            pump(idle)
            try await noteCapture("after \(Int(idle)) s idle", ticker, left)
        }
    }
}

/// The first capture of a new Nab, pressed before and after its own warm-up can be done, and one after that.
func freezeCold() async throws {
    try await withClocks { ticker, left, _ in
        try move(W / 2, 5)
        for settle in [0.3, 0.6, 1.2] {
            stopApp()
            try launchApp(settle: settle)
            try await noteCapture("first capture, \(settle) s after launch", ticker, left)
            pump(0.3)
            try await noteCapture("  the next one", ticker, left)
        }
        // The two steps of ScreenFreezer.freeze, timed here in the harness.
        for _ in 1...3 {
            let start = CACurrentMediaTime()
            _ = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            let listed = CACurrentMediaTime()
            let take = try await quickGrab()
            let ready = CACurrentMediaTime()
            _ = try await take()
            note("in the harness: list of windows \(Int((listed - start) * 1000)) ms, picture of the display \(Int((CACurrentMediaTime() - ready) * 1000)) ms")
        }
    }
}

/// Which windows stay live above the overlay, what the system keeps there, and a window that fills the display.
func freezeLayers() async throws {
    try await withClocks { ticker, left, right in
        for level in [0, 3, 25, 101, 999, 1000, 1001, 1500] {
            left.window.level = NSWindow.Level(level)
            left.window.orderFrontRegardless()
            try move(W / 2, 5)
            try open()
            let a = try await grab()
            pump(0.5)
            let b = try await grab()
            note("a window at level \(level) is \(left.read(a) == left.read(b) ? "frozen" : "LIVE"), the one beside it \(right.read(a) == right.read(b) ? "frozen" : "LIVE")")
            if level == 0 {
                let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
                let above = list.prefix { $0[kCGWindowOwnerPID as String] as? pid_t != app?.processIdentifier }
                note("windows in front of the overlay: \(above.map { "\($0[kCGWindowOwnerName as String] ?? "?") level \($0[kCGWindowLayer as String] ?? "?")" })")
                pump(1.5)
                note("macOS tells the covered window that it is \(left.window.occlusionState.contains(.visible) ? "visible" : "hidden")")
            }
            try key(kVK_Escape)
            closes("closed")
            pump(0.2)
        }
        left.window.level = .normal

        let full = Clock("Full", screen.frame, .systemBrown, ticker, borderless: true)
        defer { full.window.orderOut(nil) }
        pump(0.5)
        try move(W / 2, H / 2)
        try open()
        pump(0.5)
        let a = try await grab()
        note("a window that fills the display shows \(text(since(pressedAt, ticker, full.read(a)))) after the press, overlay seen at \(text(Int((overlayAt - pressedAt) * 1000)))")
        pump(2)
        try key(kVK_Return)
        pump(0.5)
        note("and \(text(since(pressedAt, ticker, full.read(try await grab())))) once picked")
        try key(kVK_Escape)
        closes("closed")
    }
}
