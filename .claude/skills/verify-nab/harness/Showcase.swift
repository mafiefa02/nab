import AppKit
import Carbon.HIToolbox
import ScreenCaptureKit

/// Makes the pictures and the film of docs/media with the real Nab, on the desktop of Scene.swift.

// MARK: The stage

/// Through this, the cover shows the windows below it, with room for their shadows. It hides the edges of the display, because
/// the menu bar throws a shadow there and a Dock that hides itself can slide in.
private var opening = CGRect.zero

/// What the film and the pictures of the display show, in top-left points. macOS puts a dot at the top right while the screen is
/// recorded, and Nab's still has it too, so both leave out the strip with the dot.
private let view = CGRect(x: 0, y: 24, width: W, height: H - 24)

/// Set while the pointer rests during a capture. See `wait`.
private var pointerRests = false

/// Like `pump`, but also hands out events, as a normal app does. Without them our windows look inactive and take no keys.
/// During a capture they stay in line, because fetching them puts an arrow in place of Nab's own pointer. Nab takes it back when the
/// mouse moves. When it rests for long, macOS would take us for an app that hangs and show its spinning pointer, so then
/// they are fetched, and the crosshair that Nab had set is put back.
private func wait(_ seconds: Double) {
    let isCapturing = overlays() > 0
    if isCapturing, !pointerRests { return pump(seconds) }
    let end = Date().addingTimeInterval(seconds)
    while let event = NSApp.nextEvent(matching: .any, until: end, inMode: .default, dequeue: true) {
        if isCapturing { NSCursor.crosshair.set() } else { NSApp.sendEvent(event) }
    }
}

private func onStage(_ body: (Scene) async throws -> Void) async throws {
    guard W >= Scene.size.width, H >= Scene.size.height else {
        throw Abort("the display is \(Int(W))x\(Int(H)) pt. The showcase needs \(Int(Scene.size.width))x\(Int(Scene.size.height)).")
    }
    let scene = Scene()
    let windows = scene.windows.reduce(CGRect.null) { $0.union($1.frame) }
    opening = windows.insetBy(dx: -50, dy: -50).intersection(CGRect(x: 2, y: 2, width: W - 4, height: H - 48))
    let before = (floorWindow.contentView, coverWindow.contentView)
    floorWindow.contentView = Wallpaper()
    coverWindow.isOpaque = false
    coverWindow.backgroundColor = .clear
    coverWindow.hasShadow = false
    coverWindow.ignoresMouseEvents = true
    coverWindow.contentView = Wallpaper(opening: opening)
    defer {
        scene.hide()
        (floorWindow.contentView, coverWindow.contentView) = before
        coverWindow.isOpaque = true
        coverWindow.ignoresMouseEvents = false
    }
    scene.show()
    wait(0.5)
    scene.checklist.orderFrontRegardless() // becoming active puts the key window in front
    try await body(scene)
}

/// Windows that are not ours and could be seen: over the cover, or through its opening. Ends at the floor, which hides the rest.
private func guests() throws -> [Stranger] {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    let seen = CGRect(x: opening.minX, y: H - opening.maxY, width: opening.width, height: opening.height)
    var found: [Stranger] = [], isOverCover = true
    for window in list {
        let number = window[kCGWindowNumber as String] as? Int
        if number == floorWindow.windowNumber {
            guard !isOverCover else { break }
            return found
        }
        if number == coverWindow.windowNumber { isOverCover = false }
        let pid = window[kCGWindowOwnerPID as String] as? pid_t, layer = window[kCGWindowLayer as String] as? Int ?? 0
        if pid == getpid() || pid == app?.processIdentifier || layer == Int(CGWindowLevelForKey(.cursorWindow)) { continue }
        let owner = window[kCGWindowOwnerName as String] as? String ?? "pid \(pid ?? 0)"
        // The Dock and the menu bar belong to see-through windows as large as the screen. What they draw is behind the cover.
        if !isOverCover, ["Dock", "Window Server"].contains(owner) { continue }
        guard let bounds = window[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: bounds),
              isOverCover || frame.intersects(seen) else { continue }
        found.append(Stranger(owner: "\(owner) (level \(layer), \(Int(frame.width))x\(Int(frame.height)) at \(Int(frame.minX)),\(Int(frame.minY)))", frame: frame))
    }
    throw Abort("our floor or our cover is not on screen")
}

// MARK: Files

private func write(_ image: CGImage, _ name: String, width: Int? = nil, isOpaque: Bool = false) throws {
    let width = width ?? image.width, height = Int((Double(image.height) * Double(width) / Double(image.width)).rounded())
    let alpha: CGImageAlphaInfo = isOpaque ? .noneSkipLast : .premultipliedLast
    guard let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: alpha.rawValue
    ) else { throw Abort("could not draw \(name)") }
    context.interpolationQuality = .high
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    let file = output.appendingPathComponent(name + ".png")
    guard let result = context.makeImage(),
          let destination = CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil)
    else { throw Abort("could not write \(file.path)") }
    CGImageDestinationAddImage(destination, result, nil)
    guard CGImageDestinationFinalize(destination) else { throw Abort("could not write \(file.path)") }
}

/// Saves the whole display, only if nobody else was on it when Nab froze it and is not now.
private func shoot(_ name: String, showsCursor: Bool, _ frozen: [Stranger]) async throws {
    let before = try guests()
    let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) else { throw Abort("no display") }
    let settings = SCStreamConfiguration()
    settings.width = Int(W * S)
    settings.height = Int(H * S)
    settings.showsCursor = showsCursor
    let image = try await SCScreenshotManager.captureImage(
        contentFilter: SCContentFilter(display: display, excludingWindows: []), configuration: settings
    )
    if let guest = (frozen + before + (try guests())).first {
        return check(false, "\(name) not saved: \(guest.owner) is in the picture")
    }
    guard let image = image.cropping(to: pixels(view)) else { throw Abort("could not crop \(name)") }
    try write(image, name, width: 2400, isOpaque: true)
    check(true, "\(name) is saved")
}

/// Saves one window of our Nab with its shadow on a clear background. Nothing else can be in it.
private func shootWindow(_ name: String, isDark: Bool) throws {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    guard let window = list.first(where: {
        $0[kCGWindowOwnerPID as String] as? pid_t == app?.processIdentifier && $0[kCGWindowLayer as String] as? Int == 0
    }), let number = window[kCGWindowNumber as String] as? Int else { throw Abort("Nab has no window for \(name)") }
    let file = state.appendingPathComponent("window.png")
    defer { try? FileManager.default.removeItem(at: file) }
    let tool = Process()
    tool.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    tool.arguments = ["-x", "-l", "\(number)", file.path]
    try tool.run()
    tool.waitUntilExit()
    guard let source = CGImageSourceCreateWithURL(file as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { throw Abort("could not capture the window for \(name)") }
    // A strip near the bottom of the window, which is its background in every one of them.
    let strip = bytes(image.cropping(to: CGRect(x: image.width / 3, y: image.height * 3 / 4, width: image.width / 3, height: 20))!)
    let light = Double(strip.reduce(0) { $0 + Int($1) }) / Double(strip.count) / 255
    let name = isDark ? name + "-dark" : name
    guard (light < 0.5) == isDark else { return check(false, "\(name) not saved: the window has the other appearance (\(light))") }
    try write(image, name)
    check(true, "\(name) is saved")
}

func saveIcon(of app: String, to file: URL) throws {
    let side = 512
    guard let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
        isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )?.retagging(with: .sRGB) else { throw Abort("could not draw the icon") }
    NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance {
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSWorkspace.shared.icon(forFile: app).draw(in: NSRect(x: 0, y: 0, width: side, height: side))
    }
    try bitmap.representation(using: .png, properties: [:])?.write(to: file)
}

// MARK: Hands

/// Moves the pointer like a hand: slow, fast, slow, and along a slight curve.
private func glide(to end: CGPoint, _ seconds: Double, holding: Bool = false) throws {
    let start = pointer(), began = CACurrentMediaTime(), bend: CGFloat = holding ? 0 : 0.06
    let middle = CGPoint(x: (start.x + end.x) / 2 - (end.y - start.y) * bend, y: (start.y + end.y) / 2 + (end.x - start.x) * bend)
    var time = 0.0
    while time < 1 {
        time = min(1, (CACurrentMediaTime() - began) / seconds)
        let t = CGFloat(time * time * time * (10 - 15 * time + 6 * time * time))
        func along(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat) -> CGFloat { (1 - t) * (1 - t) * a + 2 * t * (1 - t) * b + t * t * c }
        try mouse(holding ? .leftMouseDragged : .mouseMoved, at(along(start.x, middle.x, end.x), along(start.y, middle.y, end.y)))
        wait(0.002)
    }
}

private func press() throws {
    try mouse(.leftMouseDown, pointer())
    wait(0.07)
    try mouse(.leftMouseUp, pointer())
}

private func draw(from start: CGPoint, to end: CGPoint) throws {
    try glide(to: start, 0.45)
    wait(0.15)
    try mouse(.leftMouseDown, start)
    try glide(to: end, 0.6, holding: true)
    wait(0.1)
    try mouse(.leftMouseUp, end)
}

/// The middle of a button of the toolbar under a window. See `boxButton`.
private enum ToolbarButton: CGFloat {
    case arrow = 56, blur = 126
    func place(under target: CGRect) -> CGPoint { at(target.midX - 154 + rawValue, target.maxY + 29) }
}

/// `--reduce-motion` and the like have the same purpose: to change Nab, and nothing on the Mac.
private let light = ["-NSRequiresAquaSystemAppearance", "YES"], dark = ["-AppleInterfaceStyle", "Dark"]

/// What is worth a mark in the report.
private struct Places {
    let report, friday, token, signUps, chart: CGRect
    /// The arrow points at the tallest bar, from a text that stands above the low ones.
    var arrow: (start: CGPoint, end: CGPoint) { (at(friday.minX - 118, friday.minY + 34), at(friday.minX - 10, friday.minY + 14)) }
    var text: CGPoint { at(arrow.start.x - 124, arrow.start.y + 2) }
    var blur: CGRect { token.insetBy(dx: -10, dy: -8) }

    init(_ scene: Scene) {
        func place(_ name: String) -> CGRect { scene.place(of: name, in: scene.report) }
        report = frame(scene.report)
        (friday, token, signUps, chart) = (place("Fri"), place("token"), place("sign-ups"), place("chart"))
    }
}

// MARK: The film

func showcaseHero() async throws {
    try await onStage { scene in
        try launchApp(arguments: light)
        let places = Places(scene), notes = frame(scene.notes), checklist = frame(scene.checklist)
        let caption = KeyCaption(middle: places.report.midX)
        defer { caption.hide() }
        func showing(_ keys: [String], for seconds: Double) {
            caption.show(keys)
            wait(seconds)
            caption.fade()
        }

        try move(checklist.midX, checklist.minY + 60)
        try await film("hero", of: view, guests: guests) {
            wait(0.7)
            try open()
            showing(["⇧", "⌘", "X"], for: 0.75)
            try glide(to: at(notes.midX, notes.midY - 60), 0.7)
            wait(0.3)
            try glide(to: at(places.report.midX - 60, places.report.midY + 60), 0.8)
            wait(0.35)
            try press()
            wait(0.4)

            try glide(to: ToolbarButton.arrow.place(under: places.report), 0.45)
            wait(0.15)
            try press()
            wait(0.2)
            try draw(from: places.arrow.start, to: places.arrow.end)
            wait(0.3)
            try key(kVK_ANSI_1)
            try glide(to: places.text, 0.4)
            wait(0.1)
            try press()
            wait(0.2)
            for letter in "Best day yet" { try type(String(letter)) }
            wait(0.2)
            try glide(to: ToolbarButton.blur.place(under: places.report), 0.45)
            wait(0.15)
            try press()
            wait(0.2)
            try draw(from: places.blur.origin, to: at(places.blur.maxX, places.blur.maxY))
            wait(0.5)

            let picture = try copied { try key(kVK_Return) }
            check(picture?.width == Int(places.report.width * S), "Return copies the report")
            NSCursor.arrow.set() // Nab's crosshair would stay until the pointer crosses into another window
            showing(["↩"], for: 0.5)
            try glide(to: at(notes.midX + 120, notes.minY + 190), 0.4)
            try press()
            wait(0.3)
            check(scene.notes.isKeyWindow, "the notes take the keyboard")
            try key(kVK_ANSI_V, .maskCommand)
            showing(["⌘", "V"], for: 0.7)
            check(scene.note.picture != nil, "and the picture")
            wait(1.2)
        }
        closes("no overlay is left")
    }
}

/// From the shortcut to the pasted picture without the mouse.
func showcaseKeyboard() async throws {
    try await onStage { scene in
        try launchApp(arguments: light)
        let report = frame(scene.report), checklist = frame(scene.checklist)
        let caption = KeyCaption(middle: report.midX)
        pointerRests = true
        defer {
            caption.hide()
            pointerRests = false
        }
        func showing(_ keys: [String], for seconds: Double) {
            caption.show(keys)
            wait(seconds)
            caption.fade()
            wait(0.25)
        }

        try move(checklist.midX, checklist.minY + 60)
        try await film("keyboard", of: view, guests: guests) {
            wait(0.8)
            try open()
            showing(["⇧", "⌘", "X"], for: 0.9)
            for _ in 0..<2 {
                try key(kVK_Tab)
                showing(["tab"], for: 0.7)
            }
            try key(kVK_Return)
            showing(["↩"], for: 0.8)
            let picture = try copied { try key(kVK_Return) }
            check(picture?.width == Int(report.width * S), "Tab and Return copy the report")
            NSCursor.arrow.set()
            showing(["↩"], for: 0.7)
            try key(kVK_ANSI_V, .maskCommand)
            showing(["⌘", "V"], for: 0.8)
            check(scene.note.picture != nil, "and the notes get it")
            wait(1.2)
        }
        closes("no overlay is left")
    }
}

// MARK: The stills

func showcaseStills() async throws {
    try await onStage { scene in
        try launchApp(arguments: light)
        let places = Places(scene), notes = frame(scene.notes), checklist = frame(scene.checklist)
        let overReport = at(places.report.midX - 60, places.report.midY + 60)
        /// Who was on screen when Nab froze it.
        var frozen: [Stranger] = []
        func start(at point: CGPoint) throws {
            try move(point.x, point.y)
            frozen = try guests()
            try open()
            frozen += try guests()
            wait(0.5)
        }
        func pick(_ area: CGRect) throws {
            try start(at: area.origin)
            try drag(area)
        }
        func pick(windowAt point: CGPoint) throws {
            try start(at: point)
            try press()
            wait(0.4)
        }
        func keep() throws -> CGImage? { defer { wait(0.2) }; return try copied { try key(kVK_Return) } }

        try start(at: overReport)
        try await shoot("pick-window", showsCursor: true, frozen)
        try key(kVK_Escape)
        closes("Escape closes")

        let area = CGRect(
            x: places.chart.minX - 16, y: places.chart.minY - 44,
            width: places.friday.maxX + 12 - places.chart.minX + 16, height: places.chart.height + 56
        )
        try start(at: area.origin)
        try mouse(.leftMouseDown, area.origin)
        try glide(to: at(area.maxX, area.maxY), 0.4, holding: true)
        wait(0.3)
        try await shoot("pick-area", showsCursor: true, frozen)
        try mouse(.leftMouseUp, at(area.maxX, area.maxY))
        wait(0.2)
        check(try keep() != nil, "the chart is copied")

        // More for the screenshots window.
        try pick(windowAt: at(checklist.midX, checklist.minY + 60))
        _ = try keep()
        try pick(windowAt: overReport)
        _ = try keep()
        try pick(CGRect(x: places.chart.minX - 16, y: places.signUps.minY - 12, width: 420, height: places.signUps.height + 24))
        try key(kVK_ANSI_3)
        try drag(places.signUps.insetBy(dx: -10, dy: -6))
        _ = try keep()
        // Almost the whole display, but not the recording dot of macOS, nor the edge that calls the Dock.
        try pick(CGRect(x: 30, y: 40, width: W - 60, height: H - 80))
        _ = try keep()

        try pick(windowAt: overReport)
        try key(kVK_ANSI_2)
        try drag(places.arrow.start, places.arrow.end)
        try key(kVK_ANSI_1)
        try click(places.text.x, places.text.y)
        try type("Best day yet")
        try key(kVK_Escape)
        try key(kVK_ANSI_3)
        try drag(places.signUps.insetBy(dx: -12, dy: -8))
        try key(kVK_ANSI_4)
        try drag(places.blur)
        try move(places.report.midX, places.report.maxY + 120)
        wait(0.3)
        try await shoot("markup", showsCursor: false, frozen)
        let marked = try keep()
        check(marked?.width == Int(places.report.width * S) && marked.map { alpha($0, 0, 0) } == 0, "the marked report is copied, with clear corners")
        if frozen.isEmpty, let data = pasteboard.data(forType: .png) {
            try data.write(to: output.appendingPathComponent("copied.png"))
        }

        scene.note.picture = marked
        wait(0.3)
        try pick(windowAt: at(notes.midX, notes.maxY - 60))
        _ = try keep()
        try pick(CGRect(x: places.friday.minX - 130, y: places.friday.minY - 20, width: 240, height: places.friday.height + 50))
        _ = try keep()
        check(waitUntil(2) { savedPictures().count == 8 } != nil, "eight screenshots are saved (\(savedPictures().count))")
    }
}

/// Needs the screenshots that `showcaseStills` left.
func showcaseWindows() async throws {
    try await onStage { scene in
        scene.hide()
        try spreadOverDays()
        nabMayBeInFront = true
        defer { nabMayBeInFront = false }
        func takeFront() throws {
            NSApp.activate(ignoringOtherApps: true)
            guard waitUntil(2, { isFront(getpid()) }) != nil else { throw Abort("could not bring the test window to the front") }
        }
        for (isDark, arguments) in [(false, light), (true, dark)] {
            try launchApp(.again, arguments: arguments)
            _ = try openScreenshots()
            try key(kVK_RightArrow, times: 2) // to the marked report
            wait(0.3)
            try shootWindow("screenshots", isDark: isDark)
            _ = try openSettings()
            try shootWindow("settings", isDark: isDark)
            try key(kVK_Escape)
            wait(0.2)
            try key(kVK_Escape)
            check(isBackWithUs(), "both windows close")
            stopApp()
            try takeFront()
        }
        for (isDark, arguments) in [(false, light), (true, dark)] {
            if app != nil { stopApp() }
            try launchApp(.new, arguments: arguments)
            wait(2.5) // the keys on the card press themselves once
            try shootWindow("onboarding", isDark: isDark)
            try takeFront()
        }
    }
}

/// Moves the older screenshots to earlier days, as if they had been taken then. Their time is in the file name.
private func spreadOverDays() throws {
    let files = savedPictures(), days = [4, 4, 4, 1, 1, 0, 0, 0]
    guard files.count == days.count else { throw Abort("the screenshots of the stills are missing. Run both together.") }
    for (file, days) in zip(files, days) where days > 0 {
        var parts = file.lastPathComponent.split(separator: "-").map(String.init)
        parts[1] = String(Int(parts[1])! - days * 86_400_000)
        try FileManager.default.moveItem(at: file, to: file.deletingLastPathComponent().appendingPathComponent(parts.joined(separator: "-")))
    }
}
