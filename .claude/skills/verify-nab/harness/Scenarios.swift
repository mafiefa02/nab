import AppKit
import Carbon.HIToolbox

struct Scenario {
    /// Hides the menu bar and the Dock as well.
    var covered = true
    var launches = true
    let body: () async throws -> Void
}

let publicScenarios = ["area", "editor", "windows", "keyboard", "menu", "history", "settings", "onboarding", "freeze"]
let scenarios: [String: Scenario] = [
    "area": Scenario(body: area),
    "editor": Scenario(body: editor),
    "windows": Scenario(covered: false, body: windows),
    "keyboard": Scenario(body: keyboard),
    "menu": Scenario(covered: false, launches: false, body: menu),
    "history": Scenario(covered: false, body: history),
    "settings": Scenario(covered: false, body: settings),
    "onboarding": Scenario(covered: false, launches: false, body: onboarding),
    "freeze": Scenario(covered: false, body: freeze),
    // Measurements behind `freeze`. See features/freeze.md.
    "_freeze-shadow": Scenario(covered: false, body: touching),
    "_freeze-times": Scenario(covered: false, body: freezeTimes),
    "_freeze-still": Scenario(covered: false, body: freezeStill),
    "_freeze-cold": Scenario(covered: false, body: freezeCold),
    "_freeze-idle": Scenario(covered: false, body: freezeAfterIdle),
    "_freeze-memory": Scenario(covered: false, body: freezeMemory),
    "_freeze-layers": Scenario(covered: false, body: freezeLayers),
    // Pictures of the capture indicator, to look at. See features/indicator.md.
    "_look": Scenario(launches: false) { try await look([]) },
    "_look-contrast": Scenario(launches: false) { try await look(["--increase-contrast"]) },
    "_look-entrance": Scenario(launches: false, body: recordEntrance),
    // The media in docs/media. `verify showcase` runs them, in this order.
    "_showcase-hero": Scenario(launches: false, body: showcaseHero),
    "_showcase-keyboard": Scenario(launches: false, body: showcaseKeyboard),
    "_showcase-stills": Scenario(launches: false, body: showcaseStills),
    "_showcase-windows": Scenario(launches: false, body: showcaseWindows),
    // For prove-restore only.
    "_copy": Scenario(body: overwriteClipboard),
    "_broken": Scenario { try await overwriteClipboard(); throw Abort("broken on purpose") },
    "_hold": Scenario { try await overwriteClipboard(); pump(30) },
    // Both must end with STOPPED. See "Alerts of macOS" in SKILL.md.
    "_alert": Scenario { try showAlert(); pump(3); check(false, "an alert stops the run") },
    "_alert-click": Scenario { try showAlert(); sleep(1); try click(60, 800); check(false, "an alert stops a click") },
]

/// An alert of our own that asks for nothing and closes by itself. macOS draws it like the ones that ask for a permission.
func showAlert() throws {
    let text = [
        kCFUserNotificationAlertHeaderKey: "Nab is being tested", kCFUserNotificationAlertMessageKey: "This closes by itself.",
    ] as CFDictionary
    guard CFUserNotificationCreate(nil, 4, CFOptionFlags(kCFUserNotificationNoteAlertLevel), nil, text) != nil else {
        throw Abort("could not show an alert")
    }
}

func overwriteClipboard() async throws {
    try open()
    try drag(selection)
    let image = try copied { try key(kVK_Return) }
    if image != nil { print("CLIPBOARD OVERWRITTEN") }
}

/// Where most scenarios select, in top-left points, and room around it for the toolbar.
let selection = CGRect(x: 360, y: 200, width: 600, height: 400)
/// The selection without its last points, where the toolbar's shadow falls on screen.
let unshaded = CGRect(x: selection.minX, y: selection.minY, width: selection.width, height: selection.height - 20)
let around = CGRect(x: 320, y: 170, width: 680, height: 500)
/// The middle of two toolbar buttons under the selection. The toolbar is 308 pt wide, and they are 91 and 206 pt from its left edge.
let boxButton = CGPoint(x: selection.midX - 63, y: selection.maxY + 29)
let outlineButton = CGPoint(x: selection.midX + 52, y: selection.maxY + 29)

func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

func setDark(_ dark: Bool) {
    for window in [floorWindow, coverWindow] { (window.contentView as? Pattern)?.dark = dark }
    pump(0.2)
}

func area() async throws {
    let reference = try await grab()
    try move(300, 300)
    note("⇧⌘X to overlay: \(try open()) ms the first time")
    check(overlays() == 1, "one overlay")
    try move(310, 310)
    check(NSCursor.currentSystem?.hotSpot == NSCursor.crosshair.hotSpot
        && NSCursor.currentSystem?.image.size == NSCursor.crosshair.image.size, "the pointer is a crosshair")

    let part = CGRect(x: 300, y: 200, width: 540, height: 354.5), before = pasteboard.changeCount
    try drag(part, release: false)
    let lit = CGRect(x: part.minX + 5, y: part.minY + 5, width: 500, height: 330)
    check(difference(try await grab().cropping(to: pixels(lit)), reference.cropping(to: pixels(lit))) == 0, "the dragged area shows the still unchanged")
    try await save("area-dragging", CGRect(x: 260, y: 170, width: 700, height: 430))
    try mouse(.leftMouseUp, at(part.maxX, part.maxY))
    pump(0.1)
    check(overlays() == 1 && pasteboard.changeCount == before, "letting go opens the editor and copies nothing")
    let image = try copied { try key(kVK_Return) }
    closes("Return closes")
    check(difference(image, reference.cropping(to: pixels(part))) == 0, "the copy is exactly what was on screen, \(image?.width ?? 0)x\(image?.height ?? 0)")
    check(NSImage(pasteboard: pasteboard)?.size == part.size, "it pastes at its natural size")
    check(image?.colorSpace == CGDisplayCopyColorSpace(CGMainDisplayID()) || image?.colorSpace?.name == reference.colorSpace?.name, "it keeps the display's colour profile")
    check(pasteboard.data(forType: .tiff) != nil, "apps that want TIFF get it")

    let count = pasteboard.changeCount
    var times: [Int] = []
    for _ in 0..<5 {
        times.append(try open())
        try key(kVK_Escape)
        closes("Escape cancels")
        pump(0.05)
    }
    note("⇧⌘X to overlay: \(times) ms")
    try key(kVK_ANSI_X, shortcut)
    usleep(25000)
    try key(kVK_Escape)
    pump(0.5)
    check(overlays() == 0, "Escape while freezing leaves no overlay")
    try key(kVK_ANSI_X, shortcut, times: 1)
    try key(kVK_ANSI_X, shortcut, times: 1)
    pump(0.5)
    check(overlays() == 1, "a quick double press opens one overlay")
    try key(kVK_ANSI_X, shortcut)
    closes("⇧⌘X while picking cancels")
    try open()
    try rightClick(400, 400)
    closes("right click cancels")
    check(pasteboard.changeCount == count, "cancelling never touched the clipboard")

    try open()
    try drag(at(W - 140, H - 100), at(W - 0.1, H - 0.1))
    let corner = try copied { try key(kVK_Return) }
    check(corner?.width == Int(140 * S) && corner?.height == Int(100 * S), "a drag into the corner reaches the last pixel")

    var closing: [Int] = [], copying: [Int] = []
    for _ in 0..<5 {
        try open()
        try key(kVK_Return, .maskShift)
        pump(0.2)
        let before = pasteboard.changeCount, start = Date()
        try key(kVK_Return)
        closing.append(Int(waitUntil(3) { overlays() == 0 } ?? -1))
        _ = waitUntil(3) { pasteboard.changeCount != before }
        copying.append(Int(Date().timeIntervalSince(start) * 1000))
        pump(0.1)
    }
    note("full-screen picture, Return to overlay gone: \(closing) ms, to clipboard: \(copying) ms")
}

func editor() async throws {
    var reference = try await grab()
    try open()
    try drag(selection)
    try await save("editor-empty", around)
    let plain = try copied { try key(kVK_Return) }
    check(difference(plain, reference.cropping(to: pixels(selection))) == 0, "Return right after the drag copies the plain picture")

    for dark in [false, true] {
        let name = dark ? "dark" : "light"
        setDark(dark)
        reference = try await grab()
        try open()
        try drag(selection)
        try key(kVK_ANSI_1)
        try click(400, 240)
        try type("Best day")
        try key(kVK_Return, .maskShift)
        try type("so far")
        pump(0.3)
        try await save("editor-typing-\(name)", around)
        try key(kVK_Escape)
        pump(0.05)
        check(overlays() == 1, "\(name): Escape only ends typing")
        try key(kVK_ANSI_2)
        try drag(at(620, 280), at(760, 340))
        try key(kVK_ANSI_C, .maskAlphaShift) // Caps Lock
        try key(kVK_ANSI_3)
        try drag(at(560, 400), at(700, 480))
        try key(kVK_ANSI_C)
        try key(kVK_ANSI_1)
        try click(740, 420)
        try type("White note")
        try key(kVK_Escape)
        try key(kVK_ANSI_C)
        try click(740, 460)
        try type("Black note")
        try key(kVK_Escape)
        try key(kVK_ANSI_C)
        try key(kVK_ANSI_4)
        try drag(at(380, 505), at(560, 540))
        try drag(at(780, 220), at(940, 380))
        try move(1000, 700)
        pump(0.1)
        let seen = try await grab()
        try await save("editor-marks-\(name)", around)

        // The strip of toolbar above its buttons has one colour only if nothing shows through.
        let strip = seen.cropping(to: pixels(CGRect(x: selection.midX - 120, y: selection.maxY + 12, width: 240, height: 1)))!
        let row = bytes(strip)
        check(stride(from: 0, to: row.count, by: 4).allSatisfy { p in (0..<3).allSatisfy { row[p + $0] == row[$0] } }, "\(name): the toolbar is opaque")

        let image = try copied { try key(kVK_ANSI_C, .maskCommand) }
        closes("\(name): ⌘C closes")
        check(difference(
            image?.cropping(to: pixels(CGRect(origin: .zero, size: unshaded.size))), seen.cropping(to: pixels(unshaded)), tolerance: 2
        ) == 0, "\(name): the copy is exactly what was seen, marks included")
        let boxEdge = image?.cropping(to: CGRect(x: 230 * S, y: 199.5 * S, width: 60 * S, height: 1))
        check(boxEdge.map { share(of: NSColor(srgbRed: 1, green: 0.84, blue: 0.04, alpha: 1), in: $0) } ?? 0 > 0.9, "\(name): C changes the colour with Caps Lock on")
        saveCopy("copied-marks-\(name)", image, of: selection, reference: reference)
    }
    try await outlines()
    setDark(false)
    reference = try await grab()

    try open()
    try drag(selection)
    try key(kVK_ANSI_3)
    try drag(at(400, 300), at(500, 400))
    let one = try await grab().cropping(to: pixels(selection))
    try drag(at(600, 300), at(700, 400))
    try key(kVK_ANSI_Z, .maskCommand)
    pump(0.1)
    check(difference(one, try await grab().cropping(to: pixels(selection)), tolerance: 2) == 0, "⌘Z removes the last mark")
    try key(kVK_ANSI_Z, shortcut)
    pump(0.1)
    check(difference(one, try await grab().cropping(to: pixels(selection)), tolerance: 2) > 100, "⇧⌘Z brings it back")
    try drag(at(100, 100), at(200, 180))
    try key(kVK_ANSI_X, shortcut)
    try rightClick(500, 500)
    check(overlays() == 1, "with marks, a drag outside, ⇧⌘X and right click are ignored")
    let count = pasteboard.changeCount
    try key(kVK_Escape)
    closes("Escape closes")
    check(pasteboard.changeCount == count, "and leaves the clipboard alone")

    try open()
    try drag(selection)
    try drag(at(100, 100), at(200, 180))
    let again = try copied { try key(kVK_Return) }
    check(again?.width == Int(100 * S) && again?.height == Int(80 * S), "without marks, a drag outside picks a new area")

    try open()
    try drag(selection)
    try key(kVK_ANSI_1)
    try click(450, 300)
    try type("Move me")
    try key(kVK_Escape)
    try drag(at(470, 300), at(670, 420))
    try click(690, 420)
    try type("!")
    let moved = try copied { try key(kVK_ANSI_KeypadEnter) }
    closes("keypad Enter copies while typing")
    saveCopy("copied-moved-text", moved, of: selection, reference: reference)

    try open()
    try drag(selection)
    try click(400, 240)
    try type("caf")
    try key(kVK_ANSI_E, .maskAlternate)
    pump(0.1)
    let typed = pasteboard.changeCount
    try key(kVK_Return)
    pump(0.2)
    check(overlays() == 1 && pasteboard.changeCount == typed, "Return first settles a half-typed accent")
    try key(kVK_Escape)
    try key(kVK_Escape)
    closes("then Escape twice closes")

    try await blurIndependence()
    try await textStaysReachable(reference)
    try await failedCopy(reference)

    try open()
    try drag(selection)
    try key(kVK_ANSI_1)
    try move(boxButton.x, boxButton.y)
    try key(kVK_Space)
    try move(400, 300)
    try key(kVK_Space)
    try key(kVK_RightArrow, .maskShift, times: 3)
    try key(kVK_DownArrow, .maskShift, times: 2)
    try key(kVK_Space)
    pump(0.1)
    let drawn = try await grab().cropping(to: pixels(unshaded))
    let box = difference(drawn, reference.cropping(to: pixels(unshaded)), tolerance: 2)
    check(box > 1500, "Space on a toolbar button, then Space draws on the picture (\(box) pixels)")
    try drag(at(620, 420), at(760, 520), release: false)
    try key(kVK_Escape)
    pump(0.1)
    check(overlays() == 1, "Escape in a mouse drag keeps the editor open")
    try mouse(.leftMouseDragged, at(770, 530))
    try mouse(.leftMouseUp, at(770, 530))
    pump(0.1)
    let survived = try copied { try key(kVK_Return) }
    check(difference(survived?.cropping(to: pixels(CGRect(origin: .zero, size: unshaded.size))), drawn, tolerance: 2) == 0, "the earlier mark survives and the dropped drag leaves nothing")

    try open()
    try drag(selection)
    try key(kVK_ANSI_1)
    try click(400, 240)
    try type("one two")
    try key(kVK_LeftArrow, .maskCommand)
    try type("X")
    try key(kVK_RightArrow, .maskCommand)
    try key(kVK_Delete, .maskCommand)
    let erased = try copied { try key(kVK_Return) }
    check(difference(erased, reference.cropping(to: pixels(selection)), tolerance: 2) == 0, "⌘→ and ⌘⌫ reach the text field")

    let bottom = CGRect(x: 500, y: H - 200, width: 400, height: 195)
    for (name, target, shown) in [
        ("bottom-edge", bottom, CGRect(x: 460, y: H - 270, width: 480, height: 270)),
        ("tiny", CGRect(x: 700, y: 400, width: 6, height: 5), CGRect(x: 520, y: 370, width: 366, height: 110)),
        ("full-screen", CGRect(x: 0, y: 0, width: W - 0.1, height: H - 0.1), CGRect(x: W / 2 - 240, y: H - 90, width: 480, height: 90)),
        ("corner", CGRect(x: W - 60, y: H - 50, width: 59.9, height: 49.9), CGRect(x: W - 340, y: H - 130, width: 340, height: 130)),
    ] {
        try open()
        try drag(target)
        try await save("toolbar-\(name)", shown)
        try key(kVK_Escape)
        closes("toolbar at \(name)")
    }
}

/// The outline is off at first, belongs to each mark, and is remembered. Leaves it off, and the colour as it was.
func outlines() async throws {
    func seen() async throws -> CGImage { pump(0.1); return try await grab() }
    func marks(_ screen: CGImage) -> CGImage? { screen.cropping(to: pixels(unshaded)) }
    func button(_ screen: CGImage) -> CGImage? {
        screen.cropping(to: pixels(CGRect(x: outlineButton.x - 17, y: outlineButton.y - 15, width: 34, height: 30)))
    }
    func same(_ a: CGImage?, _ b: CGImage?) -> Bool { difference(a, b, tolerance: 2) == 0 }

    let first = CGRect(x: 400, y: 380, width: 140, height: 80), second = first.offsetBy(dx: 240, dy: 0)
    var reference = try await grab()
    /// How much of one row of pixels above a box is not the picture under it. Only an edge reaches there: the line
    /// of the box ends 1.5 pt above it, the edge 2.5 pt. Whole pixels at 1x and 2x.
    func edge(_ box: CGRect, _ screen: CGImage) -> Double {
        let line = pixels(CGRect(x: box.minX + 10, y: box.minY - 2 - 1 / S, width: box.width - 20, height: 1 / S))
        return Double(difference(screen.cropping(to: line), reference.cropping(to: line), tolerance: 2)) / Double(line.width * line.height)
    }
    /// The pixels of a whole box that are not the picture under it.
    func drawn(_ box: CGRect, _ screen: CGImage) -> Int {
        let part = pixels(box.insetBy(dx: -4, dy: -4))
        return difference(screen.cropping(to: part), reference.cropping(to: part), tolerance: 2)
    }
    /// The pixels around the red text at 400, 300 that became near white. On the dark pattern only its edge does that,
    /// not the letters, the caret or the selection.
    func textEdge(_ screen: CGImage) -> Int {
        let area = pixels(CGRect(x: 390, y: 280, width: 170, height: 40))
        let now = bytes(screen.cropping(to: area)!), before = bytes(reference.cropping(to: area)!)
        func isWhite(_ all: [UInt8], _ p: Int) -> Bool { (0..<3).allSatisfy { all[p + $0] > 170 } }
        return stride(from: 0, to: now.count, by: 4).count { isWhite(now, $0) && !isWhite(before, $0) }
    }

    for dark in [false, true] {
        let name = dark ? "dark" : "light"
        setDark(dark)
        reference = try await grab()
        func drawAll(_ x: CGFloat) throws {
            try key(kVK_ANSI_1)
            try click(x, 240)
            try type("Best day")
            try key(kVK_Escape)
            try key(kVK_ANSI_2)
            try drag(at(x, 330), at(x + 140, 290))
            try key(kVK_ANSI_3)
            try drag(CGRect(x: x, y: 380, width: 140, height: 80))
        }
        try open()
        try drag(selection)
        try drawAll(first.minX)
        try move(1000, 700)
        let off = try await seen()
        try await save("outline-off-\(name)", around)
        try key(kVK_ANSI_O)
        let on = try await seen()
        check(same(marks(off), marks(on)), "\(name): O leaves the marks that are there as they are")
        check(!same(button(off), button(on)), "\(name): and lights up its button")
        try drawAll(second.minX)
        try move(1000, 700)
        let both = try await seen()
        try await save("outline-on-\(name)", around)
        let edges = (edge(first, both), edge(second, both))
        check(edges.0 == 0 && edges.1 > 0.8, "\(name): only the second box has an edge \(edges)")
        try key(kVK_ANSI_Z, .maskCommand)
        let undone = try await seen()
        check(drawn(second, both) > 0 && drawn(second, undone) == 0 && drawn(first, undone) > 0, "\(name): ⌘Z takes back only the last box")
        check(same(button(both), button(undone)), "\(name): and not the switch")
        try key(kVK_ANSI_Z, shortcut)
        let redone = try await seen()
        check(same(marks(both), marks(redone)) && same(button(both), button(redone)), "\(name): ⇧⌘Z brings it back as it was")
        if !dark { try key(kVK_ANSI_O) } // off for the next round, on for what follows the last
        let copy = try copied { try key(kVK_Return) }
        check(same(copy?.cropping(to: pixels(CGRect(origin: .zero, size: unshaded.size))), marks(both)), "\(name): the copy has both, exactly as seen")
    }

    try open()
    try drag(selection)
    try drag(first)
    let again = edge(first, try await seen())
    check(again > 0.8, "the next capture still draws an edge (\(again))")
    try key(kVK_ANSI_O)

    try drag(second, release: false)
    let plain = try await seen()
    try key(kVK_ANSI_O)
    let outlined = try await seen()
    check(edge(second, plain) == 0 && edge(second, outlined) > 0.8, "O in a drag shows at once, before the mouse moves")
    try mouse(.leftMouseUp, at(second.maxX, second.maxY))
    check(same(marks(outlined), marks(try await seen())), "and letting go keeps what was shown")
    try key(kVK_ANSI_O)
    try key(kVK_Escape)
    closes("Escape closes")

    try open()
    try drag(selection)
    try key(kVK_ANSI_3)
    try drag(at(400, 300), at(500, 400), release: false)
    let red = try await seen()
    try key(kVK_ANSI_C)
    let yellow = try await seen()
    check(!same(marks(red), marks(yellow)), "C in a drag shows at once too")
    let held = try copied { try key(kVK_Return) }
    try mouse(.leftMouseUp, at(500, 400))
    check(same(held?.cropping(to: pixels(CGRect(origin: .zero, size: unshaded.size))), marks(yellow)), "and Return in the drag copies what was shown")

    try open()
    try drag(selection)
    for _ in 0..<3 { try key(kVK_ANSI_C) } // red again
    try key(kVK_ANSI_1)
    try click(400, 300)
    try type("Selected")
    try move(1000, 700)
    let typing = try await seen()
    try click(outlineButton.x, outlineButton.y)
    try move(1000, 700)
    let switched = try await seen()
    let edges = (textEdge(typing), textEdge(switched))
    check(edges.0 == 0 && edges.1 > 200, "the button gives the text being typed an edge \(edges)")
    check(!same(button(typing), button(switched)), "and lights up")
    try type(" t")
    let before = textEdge(try await seen())
    try key(kVK_ANSI_O) // the real key, which `type` does not press. Only one: two stolen ones would cancel out
    let longer = try await seen()
    let after = textEdge(longer)
    check(after > before + 30, "typing goes on, and the O key types its letter (\(before), then \(after))")
    check(same(button(switched), button(longer)), "and leaves the switch alone")
    try key(kVK_Escape)
    try key(kVK_ANSI_O)
    check(same(button(typing), button(try await seen())), "O turns it off for the next mark")

    // The text has an edge and the setting is off. The first click must change the text, the second also the setting.
    try click(430, 300)
    try move(1000, 700)
    check(same(button(switched), button(try await seen())), "a text that is opened again shows its own outline")
    try key(kVK_ANSI_A, .maskCommand)
    pump(0.1)
    try await save("outline-selected-on", around)
    try click(outlineButton.x, outlineButton.y)
    try move(1000, 700)
    pump(0.1)
    try await save("outline-selected-off", around)
    try key(kVK_RightArrow) // the colour of a selection would hide an edge
    let cleared = try await seen()
    check(textEdge(cleared) == 0 && same(button(typing), button(cleared)), "the button takes the edge off it (\(textEdge(cleared)))")
    try click(outlineButton.x, outlineButton.y)
    try key(kVK_Escape)
    try key(kVK_ANSI_3)
    try drag(second)
    try move(1000, 700)
    let last = try await seen()
    check(textEdge(last) > 200 && same(button(switched), button(last)), "and gives it back (\(textEdge(last)))")
    check(edge(second, last) > 0.8, "and the next new mark follows that choice")
    try key(kVK_ANSI_O)
    try key(kVK_Escape)
    closes("Escape closes, with the outline off")
}

/// Two copies of a picture that differs only under the blur must be the same.
func blurIndependence() async throws {
    let hidden = CGRect(x: 500, y: 300, width: 150, height: 60)
    func blurredCopy() throws -> CGImage? {
        try open()
        try drag(selection)
        try key(kVK_ANSI_4)
        try drag(hidden)
        return try copied { try key(kVK_Return) }
    }
    let first = try blurredCopy()
    let secret = Fill(frame: NSRect(x: hidden.minX + 5, y: H - hidden.maxY + 5, width: hidden.width - 10, height: hidden.height - 10))
    secret.color = .black
    secret.clipsToBounds = true
    coverWindow.contentView?.addSubview(secret)
    pump(0.2)
    let plain = try await grab()
    let second = try blurredCopy()
    secret.removeFromSuperview()
    pump(0.2)
    let changed = try await grab()
    check(difference(plain, changed) > 5000, "(the two pictures differ under the blur)")
    check(difference(first, second) == 0, "what is under a blur has no effect on the copy")
}

func textStaysReachable(_ reference: CGImage) async throws {
    try open()
    try drag(selection)
    try key(kVK_ANSI_1)
    try click(700, 400)
    try type("Reachable")
    try key(kVK_Escape)
    try drag(at(780, 400), at(selection.minX + 1, 400)) // held by its last letters
    let image = try copied { try key(kVK_Return) }
    let strip = pixels(CGRect(x: 0, y: 0, width: 18, height: selection.height))
    let edge = CGRect(x: 14 * S, y: 0, width: 4 * S, height: selection.height * S)
    check(difference(image?.cropping(to: strip.intersection(edge)), reference.cropping(to: edge.offsetBy(dx: selection.minX * S, dy: selection.minY * S)), tolerance: 2) > 10, "text dragged past the edge stays reachable")
}

/// Makes the clipboard refuse Nab's picture by taking it over in the middle of the write, as another app might.
func failedCopy(_ reference: CGImage) async throws {
    func children(_ element: AXUIElement, _ name: String) -> [AXUIElement] {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(element, name as CFString, &value)
        return value as? [AXUIElement] ?? []
    }
    let process = AXUIElementCreateApplication(app!.processIdentifier)
    func alertButton() -> AXUIElement? {
        func find(_ element: AXUIElement) -> AXUIElement? {
            var title: CFTypeRef?
            AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &title)
            if title as? String == "OK" { return element }
            for child in children(element, kAXChildrenAttribute) { if let found = find(child) { return found } }
            return nil
        }
        return children(process, kAXWindowsAttribute).lazy.compactMap(find).first
    }

    // The hog has to hit the moment between clearing the clipboard and writing to it, and sometimes misses.
    var button: AXUIElement?
    for _ in 1...3 where button == nil {
        try open()
        try drag(selection)
        try key(kVK_ANSI_3)
        try drag(at(400, 300), at(500, 400))
        try drag(at(600, 300), at(700, 400))
        let hog = Process()
        hog.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
        hog.arguments = ["hog", "\(app!.processIdentifier)"]
        try hog.run()
        pump(0.2)
        try key(kVK_Return)
        pump(1)
        hog.terminate()
        hog.waitUntilExit()
        kill(app!.processIdentifier, SIGCONT)
        _ = waitUntil(1.5) { alertButton() != nil }
        button = alertButton()
    }
    guard let button else {
        return check(false, "the copy could not be made to fail, so that path was not tested")
    }
    AXUIElementPerformAction(button, kAXPressAction as CFString)
    let back = waitUntil(1) { overlays() == 1 } != nil
    check(back, "after a failed copy and its alert, the editor is back")
    NSApp.activate(ignoringOtherApps: true)
    _ = waitUntil(2) { NSWorkspace.shared.frontmostApplication?.processIdentifier == getpid() }
    guard back else { return }
    try key(kVK_ANSI_X, shortcut) // gives the overlay the keyboard again
    pump(0.1)
    let both = try copied { try key(kVK_Return) }
    let drawn = difference(both, reference.cropping(to: pixels(selection)), tolerance: 2)
    check(drawn > 3000, "with its marks, and Return copies them (\(drawn) pixels)")
}

func windows() async throws {
    let back = testWindow("Back", NSRect(x: 420, y: H - 570, width: 420, height: 300), .systemGreen)
    let front = testWindow("Front", NSRect(x: 620, y: H - 670, width: 420, height: 300), .systemBlue)
    defer { back.orderOut(nil); front.orderOut(nil) }
    pump(0.3)
    let b = frame(back), f = frame(front), region = CGRect(x: 380, y: 200, width: 700, height: 500)
    let reference = try await grab()

    try move(f.midX, f.midY)
    try open()
    pump(0.4)
    try await save("window-hover", region)
    let hovering = try await grab()
    func colour(_ image: CGImage, _ x: CGFloat, _ y: CGFloat) -> [Int] {
        bytes(image.cropping(to: CGRect(x: x * S, y: y * S, width: 1, height: 1))!).prefix(3).map(Int.init)
    }
    let corners = [at(f.minX + 1, f.minY + 1), at(f.maxX - 2, f.minY + 1), at(f.minX + 1, f.maxY - 2), at(f.maxX - 2, f.maxY - 2)]
    // The fourth one is over the green window, where neither check would tell anything.
    let onDesktop = corners.filter { !b.contains($0) }
    check(onDesktop.count == 3 && onDesktop.allSatisfy { corner in
        let was = colour(reference, corner.x, corner.y).reduce(0, +), now = colour(hovering, corner.x, corner.y).reduce(0, +)
        return Double(now) < Double(was) * 0.8
    }, "outside the round corners of the highlighted window, the screen is darker")
    // Lime and mint both have much more green than one of the others: about 50 here, and up to 15 without the light.
    check(onDesktop.allSatisfy { corner in
        let now = colour(hovering, corner.x, corner.y)
        return now[1] - min(now[0], now[2]) > 30
    }, "and the light follows the round corners")
    let count = pasteboard.changeCount
    try click(f.midX, f.midY)
    pump(0.3)
    check(overlays() == 1 && pasteboard.changeCount == count, "a click opens the editor and copies nothing")
    let clicked = try copied { try key(kVK_Return) }
    let inner = CGRect(x: 20, y: 40, width: f.width - 40, height: f.height - 70)
    check(difference(clicked?.cropping(to: pixels(inner)), reference.cropping(to: pixels(inner.offsetBy(dx: f.minX, dy: f.minY)))) == 0, "the clicked window matches the screen")
    saveCopy("copied-window-front", clicked, of: front)

    try open()
    try key(kVK_Tab)
    pump(0.4)
    try await save("window-tab-to-covered", region)
    let overlap = b.intersection(f).insetBy(dx: 20, dy: 40)
    let shown = try await grab().cropping(to: pixels(overlap))!
    check(share(of: .systemGreen, in: shown) > 0.5, "Tab to a covered window shows that window, not the one in front")
    let beforePick = pasteboard.changeCount
    try key(kVK_Return)
    pump(0.35)
    check(overlays() == 1 && pasteboard.changeCount == beforePick, "Return on a window opens the editor and copies nothing")
    try key(kVK_ANSI_4)
    try drag(at(b.minX + 1, b.minY + 1), at(b.minX + 120, b.minY + 60))
    try key(kVK_ANSI_2)
    try drag(at(b.minX + 60, b.maxY - 60), at(b.maxX - 80, b.midY))
    try move(390, 690)
    pump(0.1)
    try await save("window-editor", region)
    let covered = try copied { try key(kVK_Return) }
    if let covered {
        check(alpha(covered, covered.width - 1, 0) == 0 && alpha(covered, covered.width - 1, covered.height - 1) == 0, "corners stay clear")
        check(alpha(covered, 4, 4) == 255, "and a blur over a corner is solid")
    }
    saveCopy("copied-window-covered", covered, of: back)

    // No move event before the press, so only the press itself says where the pointer is.
    try move(f.maxX - 20, f.maxY - 20)
    try open()
    let fresh = at(b.minX + 40, b.minY + 100)
    try mouse(.leftMouseDown, fresh)
    try mouse(.leftMouseUp, fresh)
    pump(0.35)
    let pressed = try copied { try key(kVK_Return) }
    check(pressed.map { share(of: .systemGreen, in: $0) } ?? 0 > 0.5, "a press at a new point picks the window there")
    try move(f.midX, f.midY)
    try open()
    try key(kVK_Tab)
    try mouse(.leftMouseDown, at(f.midX, f.midY))
    try mouse(.leftMouseUp, at(f.midX, f.midY))
    pump(0.35)
    let kept = try copied { try key(kVK_Return) }
    check(kept.map { share(of: .systemGreen, in: $0) } ?? 0 > 0.5, "a click without moving keeps the Tab choice")

    try open()
    for step in 0..<60 { try mouse(.mouseMoved, step % 2 == 0 ? at(b.minX + 40, b.minY + 100) : at(f.maxX - 40, f.maxY - 40)) }
    pump(0.3)
    let settled = try await grab().cropping(to: pixels(f.insetBy(dx: 20, dy: 40)))
    check(difference(settled, reference.cropping(to: pixels(f.insetBy(dx: 20, dy: 40)))) == 0, "after racing over windows, the last one is shown")
    let racing = Date()
    let raced = try copied(within: 3) { try key(kVK_Return); _ = waitUntil(0.15) { false }; try key(kVK_Return) }
    check(raced?.width == Int(f.width * S), "and it is picked without a queue of captures")
    note("pick and copy after racing: \(Int(Date().timeIntervalSince(racing) * 1000)) ms, of which 250 ms is waiting")

    try move(W / 2, 5)
    try open()
    try click(W / 2, 5)
    let nothing = pasteboard.changeCount
    try key(kVK_Return)
    pump(0.3)
    check(pasteboard.changeCount == nothing && overlays() == 1, "over the menu bar, click and Return pick nothing")
    try key(kVK_Escape)
    closes("Escape cancels")

    // Shows the menu bar, so it is compared in memory and never saved.
    try open()
    try key(kVK_Return, .maskShift)
    pump(0.2)
    let whole = try copied { try key(kVK_Return) }
    check(whole?.width == Int(W * S) && whole?.height == Int(H * S), "⇧Return picks the whole display")
    check(difference(whole?.cropping(to: pixels(region)), reference.cropping(to: pixels(region))) == 0, "and it matches the screen")

    let sheet = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 260, height: 120), styleMask: .titled, backing: .buffered, defer: false)
    let fill = Fill()
    fill.color = .systemOrange
    sheet.contentView = fill
    front.beginSheet(sheet, completionHandler: nil)
    pump(0.6)
    try open()
    try click(f.minX + 10, f.maxY - 10)
    pump(0.35)
    let withSheet = try copied { try key(kVK_Return) }
    check(withSheet.map { share(of: .systemOrange, in: $0) } ?? 0 > 0.1, "a sheet comes with its window")
    front.endSheet(sheet)
    pump(0.4)

    front.setFrameOrigin(NSPoint(x: W - 140, y: front.frame.minY))
    pump(0.2)
    try move(W - 60, f.midY)
    try open()
    try key(kVK_Return)
    pump(0.35)
    let edge = try copied { try key(kVK_Return) }
    check(edge?.width == Int(140 * S) && edge?.height == Int(f.height * S), "a window past the edge is clipped to the display")

    // Hiding a window is not enough: macOS can still capture it. It has to be destroyed.
    front.setFrameOrigin(NSPoint(x: f.minX, y: H - f.maxY))
    var doomed: NSWindow? = testWindow("Doomed", NSRect(x: 700, y: H - 600, width: 300, height: 200), .systemPurple)
    let id = CGWindowID(doomed!.windowNumber), d = frame(doomed!)
    pump(0.3)
    try move(d.midX, d.midY)
    let beforeClosing = try await grab()
    try open()
    autoreleasepool {
        doomed?.close()
        doomed = nil
    }
    let destroyed = waitUntil(2) { (CGWindowListCopyWindowInfo([.optionIncludingWindow], id) as? [Any] ?? []).isEmpty }
    check(destroyed != nil, "the test window is destroyed")
    try key(kVK_Return)
    pump(0.4)
    let gone = try copied { try key(kVK_Return) }
    let inside = CGRect(x: 20, y: 40, width: d.width - 40, height: d.height - 70)
    check(difference(gone?.cropping(to: pixels(inside)), beforeClosing.cropping(to: pixels(inside.offsetBy(dx: d.minX, dy: d.minY)))) == 0, "a window that has closed is copied as it was")

    try move(f.midX, f.maxY - 20)
    try open()
    try key(kVK_Return)
    try key(kVK_Escape)
    pump(0.4)
    check(overlays() == 0, "Escape during the window capture leaves no overlay")
}

func keyboard() async throws {
    let reference = try await grab()
    try move(400, 300)
    try open()
    try key(kVK_RightArrow)
    _ = waitUntil(0.5) { pointer() != at(400, 300) } // the first key after a launch can take 0.1 s
    pump(0.05)
    check(pointer() == at(401, 300), "an arrow moves 1 pt")
    try key(kVK_DownArrow, .maskShift)
    pump(0.05)
    check(pointer() == at(401, 350), "⇧ with an arrow moves 50 pt")
    try key(kVK_UpArrow, .maskShift)
    pump(0.05)

    try key(kVK_Space)
    try key(kVK_RightArrow, .maskShift, times: 8)
    try key(kVK_DownArrow, .maskShift, times: 6)
    try key(kVK_Escape)
    pump(0.1)
    check(overlays() == 1, "Escape drops only the keyboard drag")
    try key(kVK_LeftArrow, .maskShift, times: 8)
    try key(kVK_UpArrow, .maskShift, times: 6)
    try key(kVK_Space)
    try key(kVK_RightArrow, .maskShift, times: 8)
    try key(kVK_DownArrow, .maskShift, times: 6)
    let part = CGRect(x: 401, y: 300, width: 400, height: 300), shown = CGRect(x: 370, y: 270, width: 500, height: 400)
    try await save("keyboard-area", shown)
    try key(kVK_Space)
    pump(0.15)

    try key(kVK_ANSI_3)
    try key(kVK_LeftArrow, .maskShift, times: 2)
    try key(kVK_UpArrow, .maskShift, times: 2)
    try key(kVK_Space)
    try key(kVK_LeftArrow, .maskShift, times: 3)
    try key(kVK_UpArrow, .maskShift, times: 2)
    try key(kVK_Space)
    try key(kVK_ANSI_1)
    try key(kVK_LeftArrow, .maskShift, times: 2)
    try key(kVK_Space)
    try type("Keys only 3")
    try key(kVK_Escape)
    try key(kVK_RightArrow)
    try key(kVK_Space)
    try key(kVK_UpArrow, .maskShift)
    try key(kVK_Space)
    pump(0.2)
    let seen = try await grab()
    try await save("keyboard-editor", shown)
    let image = try copied { try key(kVK_Return) }
    let visible = CGRect(x: 0, y: 0, width: part.width, height: part.height - 20) // without the toolbar's shadow
    check(difference(
        image?.cropping(to: pixels(visible)), seen.cropping(to: pixels(visible.offsetBy(dx: part.minX, dy: part.minY))), tolerance: 2
    ) == 0, "area, box and text by keys alone, copied as seen")
    check(difference(image, reference.cropping(to: pixels(part)), tolerance: 2) > 500, "and the marks are in it")
    saveCopy("copied-keyboard", image, of: part, reference: reference)

    try move(400, 300)
    try open()
    try key(kVK_Space)
    try key(kVK_RightArrow, .maskShift, times: 8)
    try key(kVK_DownArrow, .maskShift, times: 6)
    try key(kVK_Return)
    pump(0.15)
    try key(kVK_ANSI_3)
    try key(kVK_LeftArrow, .maskShift, times: 6)
    try key(kVK_UpArrow, .maskShift, times: 4)
    try key(kVK_Space)
    try key(kVK_RightArrow, .maskShift, times: 3)
    try key(kVK_DownArrow, .maskShift, times: 2)
    try key(kVK_Space)
    let boxed = try copied { try key(kVK_Return) }
    check(boxed?.width == Int(400 * S) && boxed?.height == Int(300 * S), "Return finishes a keyboard area")
    check(difference(boxed, reference.cropping(to: pixels(CGRect(x: 400, y: 300, width: 400, height: 300))), tolerance: 2) > 1000, "and the first Space after it draws a box")

    try move(2, 2)
    try open()
    let start = Date()
    try keyDown(kVK_RightArrow)
    _ = waitUntil(4) { pointer().x >= W - 3 }
    let seconds = Date().timeIntervalSince(start)
    keyUp(kVK_RightArrow)
    pump(0.1)
    let stopped = pointer()
    pump(0.2)
    check(abs(seconds - 1.5) < 0.3, String(format: "a held arrow crosses the screen in %.2f s", seconds))
    check(pointer() == stopped, "and stops when let go")
    try move(300, 300)
    try keyDown(kVK_RightArrow)
    try keyDown(kVK_DownArrow)
    pump(0.6)
    keyUp(kVK_RightArrow)
    keyUp(kVK_DownArrow)
    pump(0.05)
    check(pointer().x > 330 && pointer().y > 330, "two arrows move diagonally")

    try move(W - 50, H - 50)
    try key(kVK_Space)
    try key(kVK_RightArrow, .maskShift, times: 2)
    try key(kVK_DownArrow, .maskShift, times: 2)
    try key(kVK_Space)
    pump(0.15)
    try move(W - 50, H - 82) // the toolbar's Copy button, above this selection
    let corner = try copied { try key(kVK_Space) }
    check(corner?.width == Int(50 * S) && corner?.height == Int(50 * S), "arrows reach the last pixel, and Space presses Copy")

    try open()
    try drag(selection)
    try move(outlineButton.x - 2, outlineButton.y - 2)
    try move(outlineButton.x, outlineButton.y)
    pump(0.2)
    try await save("toolbar-hint", CGRect(x: 500, y: 590, width: 350, height: 110))
    try key(kVK_Escape)
    closes("Escape closes")
}

func menu() async throws {
    // Take the shortcut before Nab starts, as another app would.
    var taken: EventHotKeyRef?
    RegisterEventHotKey(
        UInt32(kVK_ANSI_X), UInt32(cmdKey | shiftKey), EventHotKeyID(signature: 0x5646_5259, id: 2),
        GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &taken
    )
    defer { if let taken { UnregisterEventHotKey(taken) } }
    try launchApp()

    let item = try menuBarItem()
    func closeMenu() throws { try key(kVK_Escape); pump(0.3); leakedKeys = 0 }

    let clash = "Another app uses ⇧⌘X"
    check(openMenu(item) == ["Capture", clash, "Screenshots…", "Settings…", "Getting Started…", "Quit Nab"], "the menu says the shortcut is taken")
    try closeMenu()
    if let reference = taken { UnregisterEventHotKey(reference) }
    taken = nil
    check(openMenu(item) == ["Capture", "Screenshots…", "Settings…", "Getting Started…", "Quit Nab"], "opening the menu claims a freed shortcut and drops the note")
    try closeMenu()
    try open()
    try key(kVK_Escape)
    closes("and ⇧⌘X works without a relaunch")

    _ = openMenu(item)
    if let capture = children(item).first.map(children)?.first { press(capture) }
    check(waitUntil(2) { overlays() == 1 } != nil, "Capture in the menu opens the overlay")
    pump(0.1)

    // The icon is compared in memory only, because the menu bar is the operator's.
    var origin = CGPoint.zero, size = CGSize.zero
    if let position = value(item, "AXPosition"), let extent = value(item, "AXSize") {
        AXValueGetValue(position as! AXValue, .cgPoint, &origin)
        AXValueGetValue(extent as! AXValue, .cgSize, &size)
    }
    let icon = CGRect(origin: origin, size: size)
    try key(kVK_Escape)
    pump(0.3)
    let idle = try await grab().cropping(to: pixels(icon))
    try open()
    try drag(selection)
    _ = try copied { try key(kVK_Return) }
    pump(0.2)
    let confirming = try await grab().cropping(to: pixels(icon))
    pump(1.3)
    let after = try await grab().cropping(to: pixels(icon))
    if screen.frame.contains(icon), size.width > 0 {
        check(difference(idle, confirming, tolerance: 40) > 20, "the icon changes after copying")
        check(difference(idle, after, tolerance: 40) == 0, "and changes back about a second later")
    } else {
        note("SKIPPED the icon check: the menu bar has no room to show Nab's icon")
    }
}

/// Copies the selection and returns the exact bytes on the clipboard.
func copySelection(blurring: Bool = false) throws -> Data? {
    try open()
    try drag(selection)
    if blurring {
        try key(kVK_ANSI_4)
        try drag(CGRect(x: 450, y: 280, width: 300, height: 120))
        try key(kVK_ANSI_1)
    }
    _ = try copied { try key(kVK_Return) }
    return pasteboard.data(forType: .png)
}

/// Whether the frontmost app is back to being us, with no window of Nab left.
func isFront(_ pid: pid_t) -> Bool { NSWorkspace.shared.frontmostApplication?.processIdentifier == pid }

/// Takes the front again too. When Nab hides or gives up its Dock icon, macOS passes over this program,
/// which is not a normal app, so `handsBack` checks with the Finder who comes to the front.
func isBackWithUs() -> Bool {
    guard waitUntil(2, { nabWindow("Screenshots") == nil && nabWindow("Settings") == nil }) != nil else { return false }
    pump(0.3)
    NSApp.activate(ignoringOtherApps: true)
    floorWindow.orderFrontRegardless() // the app that macOS chose brought its windows along
    return waitUntil(2) { isFront(getpid()) } != nil
}

/// Whether the Finder is in front again after `leave`, and stays there. Sends no input, because the Finder is the operator's.
func handsBack(_ leave: (AXUIElement) -> AXUIElement?) async throws -> Bool {
    guard let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first else { throw Abort("the Finder is not running") }
    finder.activate()
    guard waitUntil(2, { isFront(finder.processIdentifier) }) != nil else { throw Abort("could not bring the Finder to the front") }
    try await reopenNab()
    guard waitUntil(3, { isFront(app!.processIdentifier) && nabWindow("Screenshots") != nil }) != nil else { throw Abort("Nab did not come to the front") }
    pump(0.5)
    guard let control = leave(AXUIElementCreateApplication(app!.processIdentifier)) else { return false }
    press(control)
    guard waitUntil(2, { nabWindow("Screenshots") == nil }) != nil else { return false }
    pump(0.6)
    return isFront(finder.processIdentifier)
}

func openScreenshots() throws -> CGRect {
    let start = Date()
    try choose("Screenshots…")
    guard waitUntil(3, { nabWindow("Screenshots") != nil
        && NSWorkspace.shared.frontmostApplication?.processIdentifier == app?.processIdentifier }) != nil,
        let frame = nabWindow("Screenshots") else { throw Abort("the screenshots window did not open") }
    note("menu to window: \(Int(Date().timeIntervalSince(start) * 1000)) ms, of which 200 ms is waiting")
    pump(0.5)
    return frame
}

func history() async throws {
    let first = try copySelection()
    check(policyBecomes(.accessory), "without a window, Nab has no Dock icon")
    check(waitUntil(2) { savedPictures().count == 1 } != nil, "a copy is saved")
    check(first != nil && (try? Data(contentsOf: savedPictures()[0])) == first, "the file is byte for byte what the clipboard got")

    let blurred = try copySelection(blurring: true)
    check(waitUntil(2) { savedPictures().count == 2 } != nil && blurred != first, "a blurred copy is saved")
    check(savedPictures().last.flatMap { try? Data(contentsOf: $0) } == blurred, "with the blur already in it, exactly as copied")

    try open()
    try drag(selection)
    try key(kVK_Escape)
    closes("a cancelled capture closes")
    pump(0.5)
    check(savedPictures().count == 2, "and is not saved")

    nabMayBeInFront = true
    defer { nabMayBeInFront = false }
    let frame = try openScreenshots()
    check(policyBecomes(.regular), "with a window open, it has one")
    try await save("history-window", frame)
    try key(kVK_Space)
    pump(0.4)
    try await save("history-large", frame)
    try key(kVK_Escape)
    pump(0.1)
    check(nabWindow("Screenshots") != nil, "Escape leaves the large view first")
    let pictures = frame.insetBy(dx: 0, dy: 30).offsetBy(dx: 0, dy: 30)
    let ringOnFirst = try await grab().cropping(to: pixels(pictures))
    try key(kVK_RightArrow)
    pump(0.2)
    let ringOnSecond = try await grab().cropping(to: pixels(pictures))
    check(difference(ringOnFirst, ringOnSecond, tolerance: 40) > 2000, "Right moves a ring that can be seen")
    let again = try copied { try key(kVK_Return) }
    check(again != nil && pasteboard.data(forType: .png) == first, "Right and Return copy the older picture, byte for byte")
    check(isBackWithUs(), "Return closes the window")
    check(policyBecomes(.accessory), "and the Dock icon goes")
    pump(0.5)
    check(savedPictures().count == 2, "copying again saves no second file")

    _ = try openScreenshots()
    try key(kVK_ANSI_M, .maskCommand)
    check(waitUntil(2) { nabWindow("Screenshots") == nil } != nil, "⌘M minimizes the window")
    check(policyBecomes(.regular), "and the Dock icon stays")
    try await reopenNab()
    check(waitUntil(2) { nabWindow("Screenshots") != nil && keyWindowTitle()?.hasPrefix("Screenshots") == true } != nil, "opening Nab again brings it back")
    pump(0.5)
    try key(kVK_Delete)
    try key(kVK_ANSI_Z, .maskCommand)
    pump(0.2)
    try key(kVK_ANSI_W, .maskCommand)
    check(isBackWithUs(), "⌘W closes the window")
    pump(0.3)
    check(savedPictures().count == 2, "⌘Z after a delete keeps the picture")

    _ = try openScreenshots()
    try key(kVK_Delete)
    pump(0.2)
    check(savedPictures().count == 2, "a deleted picture can still come back while the window is open")
    try key(kVK_Escape)
    check(isBackWithUs(), "Escape closes the window")
    check(waitUntil(2) { savedPictures().count == 1 } != nil, "and then the file is gone")
    check(savedPictures().first.flatMap { try? Data(contentsOf: $0) } == first, "and it was the selected one")

    let own = try openScreenshots()
    try key(kVK_ANSI_X, shortcut)
    check(waitUntil(2) { overlays() == 1 } != nil, "a capture starts over Nab's own window")
    pump(0.2)
    try click(own.midX, own.maxY - 40)
    pump(0.6)
    let image = try copied { try key(kVK_Return) }
    check(image?.width == Int(own.width * S) && image?.height == Int(own.height * S), "and that window can be picked, not the one behind it")

    pump(0.3)
    check(keyWindowTitle()?.hasPrefix("Screenshots") == true, "after that capture the keyboard is back in Nab's window")
    try key(kVK_ANSI_A, .maskCommand)
    try key(kVK_Delete)
    pump(0.3)
    try await save("history-deleted", frame)
    try key(kVK_ANSI_Z, .maskCommand)
    pump(0.3)
    try key(kVK_ANSI_H, .maskCommand)
    check(isBackWithUs(), "⌘H hides Nab")
    check(policyBecomes(.regular), "and the Dock icon stays")
    try open()
    try key(kVK_Escape)
    closes("a capture opens and closes while Nab is hidden")
    pump(0.3)
    check(nabWindow("Screenshots") == nil, "and does not bring the window back")

    check(try await handsBack { app in
        let menus = (value(app, "AXMenuBar") as! AXUIElement?).map(children) ?? []
        return menus.flatMap(children).flatMap(children).first { value($0, "AXTitle") as? String == "Hide Nab" }
    }, "Hide Nab brings the app before it to the front")
    check(try await handsBack { app in
        (value(app, "AXFocusedWindow") as! AXUIElement?).flatMap { value($0, "AXCloseButton") as! AXUIElement? }
    }, "and so does closing the last window")
    check(isBackWithUs(), "Nab has no window left")
    leakedKeys = 0
}

/// ⌘, from the screenshots window, which must be the key window.
func openSettings() throws -> CGRect {
    try key(kVK_ANSI_Comma, .maskCommand)
    guard waitUntil(2, { nabWindow("Settings") != nil && keyWindowTitle() == "Settings" }) != nil,
          let frame = nabWindow("Settings") else { throw Abort("⌘, did not open the settings") }
    pump(0.4)
    return frame
}

func settings() async throws {
    _ = try copySelection()
    check(waitUntil(2) { savedPictures().count == 1 } != nil, "a copy is saved")

    nabMayBeInFront = true
    defer { nabMayBeInFront = false }
    _ = try openScreenshots()
    let frame = try openSettings()
    try await save("settings-window", frame)

    let new: CGEventFlags = [.maskControl, .maskAlternate, .maskCommand]
    try key(kVK_Space)
    pump(0.2)
    try key(kVK_ANSI_W, .maskCommand)
    pump(0.2)
    check(nabWindow("Settings") != nil, "while recording, ⌘W is refused and closes nothing")
    try key(kVK_ANSI_K, new)
    pump(0.3)
    check(overlays() == 0, "recording new keys does not start a capture")
    try key(kVK_ANSI_K, new)
    check(waitUntil(2) { overlays() == 1 } != nil, "the new shortcut works at once")
    try key(kVK_Escape)
    closes("and Escape cancels that capture")

    // Down to "Keep screenshots for", then from "1 month" to "Don't keep".
    pump(0.2)
    try key(kVK_DownArrow)
    try key(kVK_Space)
    pump(0.4)
    try key(kVK_DownArrow)
    try key(kVK_Return)
    pump(0.8)
    check(savedPictures().count == 1, "nothing is deleted before the question is answered")
    try await save("settings-delete", frame.insetBy(dx: -30, dy: -60))
    try key(kVK_Return)
    pump(0.6)
    check(savedPictures().count == 1, "Return again deletes nothing, because it cancels")
    try key(kVK_Space)
    pump(0.4)
    try key(kVK_DownArrow)
    try key(kVK_Return)
    pump(0.8)
    try key(kVK_Delete, .maskCommand)
    check(waitUntil(2) { savedPictures().isEmpty } != nil, "Don't keep deletes what was saved, after ⌘⌫")
    pump(0.3)
    try key(kVK_Escape)
    pump(0.2)
    check(policyBecomes(.regular), "closing one of two windows keeps the Dock icon")
    try await save("history-not-kept", nabWindow("Screenshots") ?? .zero)
    try key(kVK_Escape)
    check(isBackWithUs(), "Escape closes both windows, one after the other")
    check(policyBecomes(.accessory), "and the Dock icon goes with the last one")

    try key(kVK_ANSI_X, shortcut)
    pump(0.5)
    check(overlays() == 0, "the old shortcut does nothing")
    try key(kVK_ANSI_K, new)
    check(waitUntil(2) { overlays() == 1 } != nil, "the new one still works")
    try drag(selection)
    check(try copied { try key(kVK_Return) } != nil, "and copies")
    pump(0.6)
    check(savedPictures().isEmpty, "without saving")
    leakedKeys = 0 // the old shortcut reached us, as it should

    try await menuBarSwitch()
}

/// Turns "Show in menu bar" off, starts Nab again, and turns it back on.
func menuBarSwitch() async throws {
    /// From the shortcut, past "Keep screenshots for".
    func flip() throws {
        try key(kVK_DownArrow, times: 2)
        try key(kVK_Space)
    }
    func closeBoth() throws {
        try key(kVK_Escape)
        guard waitUntil(2, { nabWindow("Settings") == nil && keyWindowTitle()?.hasPrefix("Screenshots") == true }) != nil else {
            throw Abort("Escape did not close the settings")
        }
        try key(kVK_Escape)
        guard isBackWithUs() else { throw Abort("the windows did not close") }
    }

    _ = try openScreenshots()
    _ = try openSettings()
    try flip()
    check(waitUntil(2) { !hasMenuBarItem() } != nil, "turning the switch off removes the menu bar item")
    pump(0.3)
    try await save("settings-no-menu-bar", nabWindow("Settings") ?? .zero)
    try closeBoth()

    stopApp()
    try launchApp(.again)
    check(!hasMenuBarItem(), "and a relaunch keeps it off")
    try await reopenNab()
    guard waitUntil(3, { keyWindowTitle()?.hasPrefix("Screenshots") == true }) != nil else {
        throw Abort("opening Nab again did not open the screenshots window")
    }
    pump(0.5)
    _ = try openSettings()
    try flip()
    check(waitUntil(2) { hasMenuBarItem() } != nil, "turning it on brings the item back")
    try closeBoth()
}

func onboarding() async throws {
    let domain = testCopy as CFString, progress = "onboarding" as CFString
    func saved() -> String? {
        CFPreferencesAppSynchronize(domain)
        return CFPreferencesCopyAppValue(progress, domain) as? String
    }
    /// The normal windows of Nab and the floor, front to back.
    func windows() -> [(number: Int, isNab: Bool, frame: CGRect)] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap {
            guard $0[kCGWindowLayer as String] as? Int == 0, let number = $0[kCGWindowNumber as String] as? Int,
                  let bounds = $0[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: bounds)
            else { return nil }
            let isNab = $0[kCGWindowOwnerPID as String] as? pid_t == app?.processIdentifier
            return isNab || number == floorWindow.windowNumber ? (number, isNab, frame) : nil
        }
    }
    func card() -> (number: Int, isNab: Bool, frame: CGRect)? { windows().first(where: \.isNab) }

    try launchApp(.new)
    guard waitUntil(3, { card() != nil }) != nil, let number = card()?.number else { throw Abort("no window opened on first launch") }
    check(true, "a window opens on first launch")
    check(policyBecomes(.regular), "with a Dock icon")

    // Nab may have come to the front. Input is only sent while we are there, and our floor must stay behind the card.
    NSApp.activate(ignoringOtherApps: true)
    guard waitUntil(2, { NSWorkspace.shared.frontmostApplication?.processIdentifier == getpid() }) != nil else {
        throw Abort("could not bring the test window to the front")
    }
    floorWindow.order(.below, relativeTo: number)
    guard waitUntil(2, { windows().first?.isNab == true }) != nil else { throw Abort("Nab's window is behind the test window") }
    pump(1.5) // the keys on the card press themselves once

    guard let frame = card()?.frame else { throw Abort("the window closed by itself") }
    try await save("onboarding-card", frame)
    try open()
    try click(frame.midX, frame.midY)
    pump(0.3)
    let image = try copied { try key(kVK_Return) }
    closes("Return closes the overlay")
    check(image?.width == Int(frame.width * S) && image?.height == Int(frame.height * S), "the copy is the whole card, \(image?.width ?? 0)x\(image?.height ?? 0)")
    pump(1.2)
    check(card()?.number == number, "the window is still there")
    if let frame = card()?.frame { try await save("onboarding-copied", frame) }
    check(saved() == "done", "onboarding is saved as done")

    stopApp()
    try launchApp(.again)
    pump(1)
    check(card() == nil, "no window opens on the next launch")
    check(policyBecomes(.accessory), "and no Dock icon shows")
}
