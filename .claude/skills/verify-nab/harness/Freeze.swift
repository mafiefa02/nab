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
    /// How solid each of its pixels is, from a picture of this window alone. Set by `checkRunning`.
    fileprivate var shape: [UInt8] = []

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
    /// How many solid pixels of this window differ between two pictures of the screen. What is behind its round corners may.
    /// The number alone is not enough: a picture can have its cells from one moment and the rest from another.
    func unlike(_ a: CGImage?, _ b: CGImage?) -> Int { unlike(a?.cropping(to: pixels(place)), b?.cropping(to: pixels(place)), isCopy: false) }
    /// The same for a copy of this window alone, which must also be as solid as the window in every pixel.
    func unlikeCopy(_ copy: CGImage?, _ screen: CGImage?) -> Int { unlike(copy, screen?.cropping(to: pixels(place)), isCopy: true) }

    private func unlike(_ a: CGImage?, _ b: CGImage?, isCopy: Bool) -> Int {
        guard let a, let b, a.width == b.width, a.height == b.height, shape.count == a.width * a.height else { return -1 }
        let x = bytes(a), y = bytes(b), width = a.width
        // On screen, the outline that Nab draws around the window runs over the edge of a round corner.
        func isOutlined(_ i: Int) -> Bool {
            let (column, row) = (i % width, i / width)
            guard min(column, width - 1 - column) < 64, min(row, a.height - 1 - row) < 64 else { return false }
            return (max(0, row - 6)...min(a.height - 1, row + 6)).contains { y in
                (max(0, column - 6)...min(width - 1, column + 6)).contains { shape[y * width + $0] < 255 }
            }
        }
        return shape.indices.count { i in
            if isCopy, x[i * 4 + 3] != shape[i] { return true }
            return shape[i] == 255 && (0..<3).contains { x[i * 4 + $0] != y[i * 4 + $0] } && (isCopy || !isOutlined(i))
        }
    }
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

/// How much newer than the still the picture of a covered window may be. The still cannot show it, so Nab asks macOS
/// for each window right after the still, front to back, and gets one about every 36 ms. The rest is room for a step of the clock.
private func newest(_ clock: Clock) -> Int {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    // Only what WindowStack counts as a window. Nab captures nothing else.
    let windows = list.filter { window in
        guard window[kCGWindowLayer as String] as? Int == 0, window[kCGWindowAlpha as String] as? Double ?? 1 > 0.01,
              let bounds = (window[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) })
        else { return false }
        return min(bounds.width, bounds.height) >= 40
    }
    return 50 * ((windows.firstIndex { $0[kCGWindowNumber as String] as? Int == clock.window.windowNumber } ?? 0) + 2)
}
/// How long after the key press the still may be taken. A number can be a frame or two old when it reaches the screen.
private let prompt = -50...200
/// How long after the key press the overlay may appear. Nothing reacts until then.
private let overlayLimit = 400
/// How much older than the still a picture may look. Both were drawn by the same clock, which steps every 25 ms.
private let older = -50
/// How long after the overlay the window under the pointer may appear whole, whatever its place.
private let pickLimit = 350

/// Equal and readable. Two numbers that cannot be read say nothing.
private func same(_ a: Int?, _ b: Int?) -> Bool { a != nil && a == b }

/// Whether the clocks still count on screen, also where another window covers them.
/// One that has stopped would make every picture of it agree. Also learns their shapes.
private func checkRunning(_ ticker: Ticker, _ clocks: [Clock]) async throws {
    let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    for clock in clocks {
        guard let window = content.windows.first(where: { $0.windowID == CGWindowID(clock.window.windowNumber) }) else {
            check(false, "the clock \(clock.window.title) is on screen")
            continue
        }
        let settings = SCStreamConfiguration()
        settings.width = Int(window.frame.width * S)
        settings.height = Int(window.frame.height * S)
        settings.ignoreShadowsSingleWindow = true
        let asked = CACurrentMediaTime()
        let image = try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: window), configuration: settings)
        clock.shape = bytes(image).enumerated().filter { $0.offset % 4 == 3 }.map(\.element)
        let age = since(asked, ticker, clock.readCopy(image))
        if !(age.map { $0 > -200 } ?? false) { check(false, "the clock \(clock.window.title) has stopped or cannot be read (\(text(age)))") }
    }
}

func freeze() async throws {
    letAppKitKnow(0.2) // for `touching`, because much later the news is gone
    try await withClocks { ticker, left, right in
        /// How much later one picture was taken than another, in milliseconds.
        func gap(_ late: Int?, _ early: Int?) -> Int? {
            guard let late, let early, let a = ticker.time(of: late), let b = ticker.time(of: early) else { return nil }
            return Int(((a - b) * 1000).rounded())
        }
        /// For a covered window, which the still does not show.
        func isClose(_ shown: Int?, _ still: Int?, _ limit: Int, _ what: String) {
            let late = gap(shown, still)
            check(late.map { (older...limit).contains($0) } ?? false, "\(what) (\(text(late)) from the still, \(older) to +\(limit) allowed)")
        }
        func isStill(_ shown: Int?, _ still: Int?, _ what: String) {
            check(same(shown, still), "\(what) (\(text(gap(shown, still))) from the still)")
        }
        /// The whole window, where the screen with nothing highlighted is the still.
        func isWhole(_ unlike: Int, _ what: String) { check(unlike == 0, "\(what), every pixel of it (\(unlike) differ)") }
        func isPrompt(_ still: Int?) {
            let late = since(pressedAt, ticker, still)
            check(late.map(prompt.contains) ?? false, "the still is from the key press (\(text(late)) after it)")
            let overlay = Int((overlayAt - pressedAt) * 1000)
            check(overlay <= overlayLimit, "the overlay is up \(overlay) ms after the key press (\(overlayLimit) allowed)")
        }

        try await checkRunning(ticker, [left, right])
        check([left, right].allSatisfy { $0.shape.count { $0 < 255 } < 4 * 48 * 48 && $0.shape.contains(0) }, "the test windows are solid but for their round corners")
        let menuBar = at(W / 2, 5)
        try move(menuBar.x, menuBar.y)
        try open()
        pump(0.3) // until the light on the edge of the display has calmed down
        let first = try await grab()
        var spots = systemSpots()
        pump(2)
        let later = try await grab()
        spots += systemSpots()
        isPrompt(left.read(first))
        check(same(left.read(first), right.read(first)), "with nothing highlighted, both windows show one moment")
        let change = changed(first, later, except: spots)
        check(change == "nothing", "and after 2 s the screen has not changed (\(change), apart from macOS's own recording dot)")
        try key(kVK_Escape)
        closes("Escape cancels")
        try await checkRunning(ticker, [left, right])

        try move(left.center.x, left.center.y)
        try open()
        let early = try await grab()
        isPrompt(left.read(early))
        pump(0.4) // until the light has passed the window on the right
        let hover = try await grab(), still = right.read(hover)
        isStill(left.read(early), still, "as soon as the overlay is up, the window under the pointer shows the still")
        isStill(left.read(hover), still, "the window under the pointer shows the still")
        pump(3)
        let waited = try await grab()
        check(same(left.read(waited), left.read(hover)) && same(right.read(waited), still), "and does not change while the pointer rests")
        try move(right.center.x, right.center.y)
        pump(0.4)
        let other = try await grab()
        check(same(left.read(other), still), "a window that is no longer highlighted shows the still again")
        isStill(right.read(other), still, "a window hovered 3 s later shows the still")
        try await save("freeze-hover-later", clocksRegion)
        try move(left.center.x, left.center.y)
        pump(0.4)
        let again = left.read(try await grab())
        isStill(again, still, "a window hovered for the second time shows the still")
        check(same(again, left.read(hover)), "and the very picture of the first time")
        try await save("freeze-hover-again", clocksRegion)
        try move(menuBar.x, menuBar.y)
        pump(0.2)
        isStill(right.read(try await grab()), still, "with nothing highlighted, the screen is the still again")
        // The still is dimmed but for an area, so this is what shows it as it is. Ending where it began, the drag picks nothing.
        let (top, end) = (at(left.place.minX - 20, left.place.minY - 20), at(right.place.maxX + 20, right.place.maxY + 20))
        try drag(top, end, release: false)
        let bare = try await grab()
        try mouse(.leftMouseDragged, top)
        try mouse(.leftMouseUp, top)
        pump(0.1)
        isWhole(left.unlike(early, bare), "the window under the pointer was the still as soon as the overlay was up")
        isWhole(left.unlike(hover, bare), "and once its own picture had come")
        isWhole(right.unlike(other, bare), "and so was the window hovered 3 s later")
        try move(left.center.x, left.center.y)
        pump(0.5)
        try click(left.center.x, left.center.y)
        pump(0.4)
        let edited = left.read(try await grab())
        isStill(edited, still, "the editor shows the still")
        try await save("freeze-editor", clocksRegion)
        let window = try copied { try key(kVK_Return) }
        isStill(left.readCopy(window), still, "a copied window is the still")
        isWhole(left.unlikeCopy(window, bare), "a copied window is the still")
        check(same(left.readCopy(window), again) && same(edited, again), "and the editor and the copy are what was highlighted")
        saveCopy("freeze-copied-window", window, of: left.window)
        try await checkRunning(ticker, [left, right])

        let reference = try await grab()
        try move(left.center.x, left.center.y)
        try open()
        pump(2)
        let beforeArea = right.read(try await grab())
        isPrompt(beforeArea)
        let part = left.place.insetBy(dx: 4, dy: 4)
        try drag(part)
        let area = try copied { try key(kVK_Return) }
        let inArea = area.flatMap { Ticker.read($0, face: CGPoint(x: -4, y: left.place.height - Ticker.size.height - 4), scale: S) }
        isStill(inArea, beforeArea, "a copied area is the still")
        saveCopy("freeze-copied-area", area, of: part, reference: reference)

        // Shows the menu bar, so it is read in memory and never saved.
        try move(left.center.x, left.center.y)
        try open()
        pump(2)
        let beforeDisplay = right.read(try await grab())
        isPrompt(beforeDisplay)
        try key(kVK_Return, .maskShift)
        pump(0.2)
        let whole = try copied { try key(kVK_Return) }
        isStill(whole.flatMap(left.read), beforeDisplay, "the left window in a copied display is the still")
        isStill(whole.flatMap(right.read), beforeDisplay, "and so is the right one")
        try await checkRunning(ticker, [left, right])

        // A full desktop. Each window costs macOS the same time, so the last one shows what many windows cost.
        let deep = Clock("Deep", NSRect(x: 60, y: 80, width: 1000, height: 600), .systemGray, ticker)
        let crowd = (1...16).map { testWindow("Crowd \($0)", NSRect(x: 100 + $0 * 12, y: 60, width: 1000, height: 640), .systemGreen) }
        right.window.orderFrontRegardless()
        left.window.orderFrontRegardless()
        // Over the number of the left window, so the still cannot stand in for the window's own picture.
        let front = Clock("Front", NSRect(x: 180, y: H - 540, width: 420, height: 268), .systemBrown, ticker)
        defer { for window in crowd + [front.window, deep.window] { window.orderOut(nil) } }
        pump(0.5)
        let (leftLimit, deepLimit) = (newest(left), newest(deep))
        try move(front.center.x, front.center.y)
        try open()
        try key(kVK_Escape)
        closes("with 20 windows, Escape cancels at once")
        try open()
        let plain = try await grab()
        isPrompt(front.read(plain))
        pump(3) // also until the light has passed the other windows
        let rested = try await grab(), among = right.read(rested)
        isStill(front.read(plain), among, "as soon as the overlay is up, the window under the pointer shows the still")
        check(left.read(rested) == nil && deep.read(rested) == nil, "the still cannot show the numbers of the covered windows")
        isStill(front.read(rested), among, "and 3 s later too")
        try key(kVK_Tab)
        pump(0.4)
        let covered = left.read(try await grab())
        isClose(covered, among, leftLimit, "a covered window is from the moment of the still")
        try await save("freeze-covered-later", clocksRegion)
        try key(kVK_Return)
        pump(0.4)
        check(same(left.read(try await grab()), covered), "the editor shows the picture that was highlighted")

        // A drag from outside the picture that ends where it began goes back to choosing a window.
        try drag(right.center, at(right.center.x + 20, right.center.y), release: false)
        try mouse(.leftMouseDragged, right.center)
        try mouse(.leftMouseUp, right.center)
        pump(0.4)
        isStill(right.read(try await grab()), among, "back from the editor, a hovered window shows the still")
        try key(kVK_Tab, .maskShift)
        pump(0.4)
        check(same(left.read(try await grab()), covered), "and the covered window the same picture as before")
        try key(kVK_Return)
        pump(0.4)
        let copy = try copied { try key(kVK_Return) }
        check(same(left.readCopy(copy), covered), "which is also what is copied")
        saveCopy("freeze-copied-covered", copy, of: left.window)

        // Pointing at the left edge of the window at the very back, before the shortcut.
        // Whoever waits for its picture should not wait for the 19 windows in front of it.
        let take = try await quickGrab()
        try move(deep.place.minX + 15, deep.center.y)
        try open()
        var soon: Int?
        while soon == nil, CACurrentMediaTime() - overlayAt < 2 { soon = deep.read(try await take()) }
        let waitedFor = Int((CACurrentMediaTime() - overlayAt) * 1000)
        check(soon != nil && waitedFor <= pickLimit, "the last of 20 windows is shown whole \(waitedFor) ms after the overlay (\(pickLimit) allowed)")
        try key(kVK_Escape)
        closes("closed")
        try open()
        try key(kVK_Return)
        try key(kVK_Escape)
        closes("Escape cancels right after a pick")

        // Only the left edge of the window at the very back shows, without its number.
        try move(menuBar.x, menuBar.y)
        try open()
        pump(2)
        let amongAgain = right.read(try await grab())
        isPrompt(amongAgain)
        try move(deep.place.minX + 15, deep.center.y)
        pump(0.4)
        isClose(deep.read(try await grab()), amongAgain, deepLimit, "the last of 20 windows is from soon after the still")
        try key(kVK_Escape)
        closes("closed")
        try await checkRunning(ticker, [left, right, front, deep])
        for window in crowd + [front.window, deep.window] { window.orderOut(nil) }
        try await seeThrough(ticker, still: right, isClose)
        try await touching()
    }
}

/// A window that is half clear at the bottom. The still shows the desktop through it, so it must come whole from its own picture.
/// `still` is a clock beside it that is not highlighted.
private func seeThrough(_ ticker: Ticker, still: Clock, _ isClose: (Int?, Int?, Int, String) -> Void) async throws {
    let size = Ticker.size
    let glass = Clock("Glass", NSRect(x: 120, y: 60, width: size.width, height: size.height * 2), .systemPurple, ticker)
    defer { glass.window.orderOut(nil) }
    glass.window.isOpaque = false
    glass.window.backgroundColor = .clear
    let root = glass.window.contentView!.layer!, lower = CALayer()
    root.backgroundColor = nil
    lower.frame = CGRect(origin: .zero, size: size)
    lower.opacity = 0.6
    root.addSublayer(lower)
    ticker.add(lower, NSColor.systemPurple.cgColor)
    pump(0.4)
    let top = frame(glass.window).height - size.height * 2
    for round in 1...3 {
        try move(glass.center.x, glass.center.y)
        try open()
        pump(0.5)
        let moment = still.read(try await grab())
        try key(kVK_Return)
        pump(0.3)
        let copy = try copied { try key(kVK_Return) }
        let solid = glass.readCopy(copy), clear = copy.flatMap { Ticker.read($0, face: CGPoint(x: 0, y: top + size.height), scale: S) }
        check(same(solid, clear), "a half clear window is one moment, copy \(round) (solid part \(text(since(pressedAt, ticker, solid))), clear part \(text(since(pressedAt, ticker, clear))) after the key press)")
        isClose(solid, moment, newest(glass), "and from soon after the still")
        check(copy.map { alpha($0, Int(size.width * S) / 2, Int((top + size.height + 20) * S)) } == 153, "and nothing behind it was copied with it")
    }
}

/// Two light windows next to each other. The copy of the one behind must not have the shadow of the other, which is
/// largest for the window that has the keyboard, and falls down. In plain view, the copy is the still, so a shadow would be in it.
func touching() async throws {
    let back = testWindow("Back", NSRect(x: 160, y: 200, width: 360, height: 260), .white)
    let front = testWindow("Front", NSRect(x: 900, y: 200, width: 360, height: 260), .white)
    defer { back.orderOut(nil); front.orderOut(nil) }
    func copyBack() throws -> CGImage? {
        front.makeKeyAndOrderFront(nil)
        letAppKitKnow(0.3)
        check(front.isKeyWindow, "the window in front has the keyboard")
        let place = frame(back)
        try move(place.midX, place.midY)
        try open()
        pump(0.4)
        try key(kVK_Return)
        pump(0.3)
        return try copied { try key(kVK_Return) }
    }
    let alone = try copyBack(), place = back.frame
    for (spot, origin) in [
        ("beside it", CGPoint(x: place.maxX, y: place.minY)), ("above it", CGPoint(x: place.minX, y: place.maxY)),
        ("beside it with the gap of macOS's tiles", CGPoint(x: place.maxX + 8, y: place.minY)),
    ] {
        front.setFrameOrigin(origin)
        let copy = try copyBack()
        let differing = difference(alone, copy)
        check(differing == 0, "a window is copied without the shadow of one \(spot) (\(differing) pixels differ)")
    }
    floorWindow.makeKey()
}

/// Lets this process handle what macOS tells it, such as that it is the app in front. Without that, no window gets the
/// look and the shadow of the one with the keyboard. Keys and clicks stay where they are.
private func letAppKitKnow(_ seconds: Double) {
    let end = Date(timeIntervalSinceNow: seconds)
    while Date() < end {
        if let event = NSApp.nextEvent(matching: [.appKitDefined, .systemDefined, .applicationDefined], until: end, inMode: .default, dequeue: true) {
            NSApp.sendEvent(event)
        }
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
            pump(0.3) // until the light on the edge of the display has calmed down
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
            if [left.read(a), left.read(b), right.read(a), right.read(b)].contains(nil) {
                check(false, "a number cannot be read with a window at level \(level)")
            } else {
                note("a window at level \(level) is \(left.read(a) == left.read(b) ? "frozen" : "LIVE"), the one beside it \(right.read(a) == right.read(b) ? "frozen" : "LIVE")")
            }
            if level == 0 {
                let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
                let above = list.prefix { $0[kCGWindowOwnerPID as String] as? pid_t != app?.processIdentifier }
                note("windows in front of the overlay: \(above.map { "\($0[kCGWindowOwnerName as String] ?? "?") level \($0[kCGWindowLayer as String] ?? "?")" })")
                pump(1.5)
                note("macOS tells the covered window that it is \(left.window.occlusionState.contains(.visible) ? "visible" : "hidden")")
            }
            try key(kVK_Escape)
            closes("closed")
            try await checkRunning(ticker, [left, right])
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

/// What the pictures of many large windows cost, and that it goes away again. macOS does not count them as Nab's
/// own memory, because ScreenCaptureKit hands them over in shared surfaces, so their size comes from vmmap.
/// The operator's own windows are captured too, below our backdrop, so this is the cost of more windows than it opens.
func freezeMemory() async throws {
    func used() throws -> String {
        let tool = Process(), pipe = Pipe()
        tool.executableURL = URL(fileURLWithPath: "/usr/bin/vmmap")
        tool.arguments = ["-summary", "\(app!.processIdentifier)"]
        tool.standardOutput = pipe
        tool.standardError = FileHandle.nullDevice
        try tool.run()
        let lines = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).split(separator: "\n")
        func column(_ name: String, _ index: Int) -> String {
            lines.first { $0.hasPrefix(name) }.map { line in
                let values = line.dropFirst(name.count).split(separator: " ")
                return values.indices.contains(index) ? String(values[index]) : "?"
            } ?? "none"
        }
        return "surfaces \(column("IOSurface", 0)), own \(column("Physical footprint:", 0))"
    }
    var windows: [NSWindow] = []
    defer { for window in windows { window.orderOut(nil) } }
    for count in [4, 25] {
        while windows.count < count {
            let step = CGFloat(windows.count)
            windows.append(testWindow("Large \(windows.count)", NSRect(x: 60 + step * 10, y: 40, width: 1100, height: 760), .systemTeal))
        }
        pump(0.5)
        try move(W / 2, 5)
        let before = try used()
        try open()
        pump(2)
        let during = try used()
        try key(kVK_Escape)
        closes("closed")
        pump(1)
        note("\(count) windows of 1100x788 pt. Before: \(before). With all pictures: \(during). A second after Escape: \(try used())")
    }
}
