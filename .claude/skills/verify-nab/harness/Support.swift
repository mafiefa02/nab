import AppKit
import Carbon.HIToolbox
import ScreenCaptureKit

struct Abort: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

let state = URL(fileURLWithPath: ProcessInfo.processInfo.environment["NAB_VERIFY_STATE"]!)
let output = URL(fileURLWithPath: ProcessInfo.processInfo.environment["NAB_VERIFY_OUT"]!)
let backupFile = state.appendingPathComponent("clipboard.plist")
let screen = NSScreen.screens[0]
let W = screen.frame.width, H = screen.frame.height, S = screen.backingScaleFactor

var failures = 0
func check(_ passed: Bool, _ what: String) {
    if !passed { failures += 1 }
    print(passed ? "  PASS" : "  FAIL", what)
}
func note(_ what: String) { print("      ", what) }
func pump(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
func waitUntil(_ limit: Double = 2, _ condition: () -> Bool) -> Double? {
    let start = Date()
    while Date().timeIntervalSince(start) < limit {
        if condition() { return Date().timeIntervalSince(start) * 1000 }
        pump(0.002)
    }
    return nil
}

// MARK: Our own windows

final class Pattern: NSView {
    var dark = false { didSet { needsDisplay = true } }
    override func draw(_ dirtyRect: NSRect) {
        let space = NSColorSpace(cgColorSpace: CGDisplayCopyColorSpace(CGMainDisplayID()))!
        let side: CGFloat = 20
        for y in 0...Int(bounds.height / side) {
            for x in 0...Int(bounds.width / side) {
                let v = CGFloat((x * 7 + y * 13) % 16) / 16 * 0.15, w = CGFloat(x % 4) * 0.05
                let color: [CGFloat] = dark ? [0.05 + v, 0.08 + v, 0.1 + w, 1] : [0.85 + v, 0.98 - v, 1 - w, 1]
                NSColor(colorSpace: space, components: color, count: 4).setFill()
                NSRect(x: CGFloat(x) * side, y: CGFloat(y) * side, width: side, height: side).fill()
            }
        }
        let style: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 14), .foregroundColor: dark ? NSColor.white : NSColor.black,
        ]
        for y in stride(from: 30, to: bounds.height, by: 60) {
            for x in stride(from: 20, to: bounds.width, by: 240) {
                ("Test card 4000 1234 \(Int(y))" as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: style)
            }
        }
    }
}

/// Counts keys that reached the app in front although Nab should have taken them.
var leakedKeys = 0
final class Backdrop: NSWindow {
    override var canBecomeKey: Bool { true }
    override func keyDown(with event: NSEvent) { leakedKeys += 1 }
}

/// Keeps the floor from filling the display, because Nab treats a window that does as a full-screen app.
let floorInset: CGFloat = 1

func backdrop(level: NSWindow.Level, frame: CGRect) -> Backdrop {
    let window = Backdrop(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.level = level
    window.animationBehavior = .none
    window.isReleasedWhenClosed = false
    window.contentView = Pattern(frame: NSRect(origin: .zero, size: frame.size))
    window.setFrame(frame, display: true)
    return window
}

/// A normal window that hides the operator's windows, so none of them can be picked.
let floorWindow = backdrop(
    level: .normal, frame: screen.frame.divided(atDistance: floorInset, from: .minXEdge).remainder
)
/// Hides the menu bar and the Dock too. Not used where windows or the menu are tested.
let coverWindow = backdrop(level: NSWindow.Level(999), frame: screen.frame)

final class Fill: NSView {
    var color = NSColor.red
    override func draw(_ dirtyRect: NSRect) {
        color.setFill()
        bounds.fill()
        for y in stride(from: 10, to: bounds.height, by: 40) {
            ("Sample row \(Int(y)) 4000 1234" as NSString).draw(
                at: NSPoint(x: 16, y: y), withAttributes: [.font: NSFont.systemFont(ofSize: 16), .foregroundColor: NSColor.white]
            )
        }
    }
}

func testWindow(_ title: String, _ frame: NSRect, _ color: NSColor) -> NSWindow {
    let window = NSWindow(contentRect: frame, styleMask: [.titled, .closable], backing: .buffered, defer: false)
    window.title = title
    window.animationBehavior = .none
    window.isReleasedWhenClosed = false
    let view = Fill()
    view.color = color
    window.contentView = view
    window.orderFrontRegardless()
    return window
}

/// Frame in top-left screen coordinates, as mouse events use them.
func frame(_ window: NSWindow) -> CGRect {
    CGRect(x: window.frame.minX, y: H - window.frame.maxY, width: window.frame.width, height: window.frame.height)
}
func pixels(_ rect: CGRect) -> CGRect {
    CGRect(x: rect.minX * S, y: rect.minY * S, width: rect.width * S, height: rect.height * S)
}

// MARK: Pictures

/// The whole screen, for comparing in memory. Only `save` writes pictures, and it checks first.
func grab() async throws -> CGImage {
    let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) else { throw Abort("no display") }
    let settings = SCStreamConfiguration()
    settings.width = Int(W * S)
    settings.height = Int(H * S)
    settings.showsCursor = false
    let image: CGImage = try await SCScreenshotManager.captureImage(
        contentFilter: SCContentFilter(display: display, excludingWindows: []), configuration: settings
    )
    return image
}

func bytes(_ image: CGImage) -> [UInt8] {
    var result = [UInt8](repeating: 0, count: image.width * image.height * 4)
    CGContext(
        data: &result, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
        space: image.colorSpace!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    return result
}

/// How many pixels differ by more than `tolerance` in any channel, also in how clear they are. -1 when the sizes differ.
func difference(_ a: CGImage?, _ b: CGImage?, tolerance: Int = 0) -> Int {
    guard let a, let b, a.width == b.width, a.height == b.height else { return -1 }
    let x = bytes(a), y = bytes(b)
    return stride(from: 0, to: x.count, by: 4).count { p in
        (0..<4).contains { abs(Int(x[p + $0]) - Int(y[p + $0])) > tolerance }
    }
}

func share(of color: NSColor, in image: CGImage) -> Double {
    let context = CGContext(
        data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
        space: image.colorSpace!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.setFillColor(color.cgColor)
    context.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
    let want = context.data!.assumingMemoryBound(to: UInt8.self), all = bytes(image)
    let hits = stride(from: 0, to: all.count, by: 4).count { p in (0..<3).allSatisfy { abs(Int(all[p + $0]) - Int(want[$0])) <= 12 } }
    return Double(hits) / Double(all.count / 4)
}

func alpha(_ image: CGImage, _ x: Int, _ y: Int) -> UInt8 { bytes(image)[(y * image.width + x) * 4 + 3] }

func pasted() -> CGImage? {
    guard let data = pasteboard.data(forType: .png), let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(source, 0, nil)
}

struct Stranger { let owner: String; let frame: CGRect }

/// Windows that are not ours and sit in front of our backdrop, where they could end up in a picture.
func strangers() throws -> [Stranger] {
    let backdrop = coverWindow.isVisible ? coverWindow : floorWindow
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    var found: [Stranger] = []
    for window in list {
        if window[kCGWindowNumber as String] as? Int == backdrop.windowNumber {
            // The menu bar and Dock belong to see-through windows as large as the screen, so their strips are listed instead.
            if backdrop === floorWindow {
                let visible = screen.visibleFrame
                let strips = [
                    CGRect(x: 0, y: 0, width: W, height: H - visible.maxY),
                    CGRect(x: 0, y: H - visible.minY, width: W, height: visible.minY),
                    CGRect(x: 0, y: 0, width: max(visible.minX, floorInset), height: H),
                    CGRect(x: visible.maxX, y: 0, width: W - visible.maxX, height: H),
                ]
                found += strips.map { Stranger(owner: "the menu bar or Dock", frame: $0) }
            }
            return found
        }
        let pid = window[kCGWindowOwnerPID as String] as? pid_t
        if pid == getpid() || pid == app?.processIdentifier { continue }
        // The mouse pointer is a window too. No picture includes it.
        if window[kCGWindowLayer as String] as? Int == Int(CGWindowLevelForKey(.cursorWindow)) { continue }
        if backdrop === floorWindow, ["Dock", "Window Server"].contains(window[kCGWindowOwnerName as String] as? String) { continue }
        if let bounds = window[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: bounds) {
            let owner = window[kCGWindowOwnerName as String] as? String ?? "pid \(pid ?? 0)"
            found.append(Stranger(owner: "\(owner) (level \(window[kCGWindowLayer as String] ?? "?"), \(Int(frame.width))x\(Int(frame.height)) at \(Int(frame.minX)),\(Int(frame.minY)))", frame: frame))
        }
    }
    throw Abort("our backdrop is not on screen")
}

/// Strangers at the moment Nab froze the screen. They stay in its still until it closes.
private var strangersInStill: [Stranger] = []

/// Who is in the region besides us, or nil when it is safe to save.
private func intruders(in region: CGRect, _ strangers: [Stranger]) -> String? {
    guard screen.frame.contains(region) else { return "something outside the display" }
    let owners = Set(strangers.filter { !$0.frame.intersection(region).isEmpty }.map(\.owner))
    return owners.isEmpty ? nil : owners.sorted().joined(separator: ", ")
}

private func write(_ image: CGImage, _ name: String) {
    let file = output.appendingPathComponent(name + ".png")
    let destination = CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, image, nil)
    if !CGImageDestinationFinalize(destination) { check(false, "could not write \(file.path)") }
}

/// Saves a region of the screen, only if nothing but our own windows was in it before and after.
func save(_ name: String, _ region: CGRect) async throws {
    let before = try strangers()
    let image = try await grab()
    if let found = intruders(in: region, before + strangersInStill + (try strangers())) {
        return check(false, "\(name) not saved: \(found) is in the picture")
    }
    if let part = image.cropping(to: pixels(region)) { write(part, name) }
}

/// Saves a copied area, only if most of it is the very pattern that our backdrop shows there.
func saveCopy(_ name: String, _ image: CGImage?, of region: CGRect, reference: CGImage) {
    let differing = difference(image, reference.cropping(to: pixels(region)), tolerance: 2)
    if let found = intruders(in: region, strangersInStill) {
        return check(false, "\(name) not saved: \(found) is in the picture")
    }
    guard let image, differing >= 0, differing * 2 < image.width * image.height else {
        return check(false, "\(name) not saved: the copy is not our test pattern")
    }
    write(image, name)
}

/// Saves a copied window, only if it has the size and colour of one of our test windows.
func saveCopy(_ name: String, _ image: CGImage?, of window: NSWindow) {
    guard let image, let fill = window.contentView as? Fill,
          image.width == Int(window.frame.width * S), image.height == Int(window.frame.height * S),
          share(of: fill.color, in: image) > 0.5
    else { return check(false, "\(name) not saved: the copy is not our test window") }
    write(image, name)
}

// MARK: Alerts of macOS

/// Processes that draw alerts for macOS, such as the ones that ask for a permission or a password.
private let alertOwners: Set = [
    "UserNotificationCenter", "SecurityAgent", "CoreServicesUIAgent", "universalAccessAuthWarn", "AuthorizationPromptService",
    "coreautha", "NetAuthAgent", "AuthKitUIMacService", "LaunchPolicyAlertAgent", "loginwindow",
]

/// Who shows an alert on top of the apps, if anyone. Only the operator may answer one, so no click or key may reach it.
func systemAlert() -> String? {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    return list.lazy.filter { window in
        let pid = window[kCGWindowOwnerPID as String] as? pid_t, layer = window[kCGWindowLayer as String] as? Int ?? 0
        let isAlert = alertOwners.contains(window[kCGWindowOwnerName as String] as? String ?? "")
            || layer == Int(CGWindowLevelForKey(.modalPanelWindow))
        return isAlert && layer >= 0 && pid != getpid() && pid != app?.processIdentifier
    }.map { $0[kCGWindowOwnerName as String] as? String ?? "an unknown process" }.first
}

/// Ends the run if an alert has come up. Called before every key and click, and ten times a second between them.
func stopOnSystemAlert() {
    guard let owner = systemAlert() else { return }
    print("STOPPED: \(alertText(owner))")
    finish(2)
}

func alertText(_ owner: String) -> String { "macOS shows an alert (\(owner)). Nothing may click it for you, so answer it yourself first." }

// MARK: Input

private let source = CGEventSource(stateID: .hidSystemState)
private var heldKeys: Set<Int> = []
private var heldButton: CGPoint?

/// Test input may only be sent while we are the app in front, so none of it can reach the operator's apps.
/// Our Nab comes to the front only when it opens a window of its own, so scenarios say when that is.
var nabMayBeInFront = false
private func requireFront() throws {
    stopOnSystemAlert()
    let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
    guard front == getpid() || nabMayBeInFront && front == app?.processIdentifier else {
        throw Abort("another app came to the front, so no more input is sent")
    }
}

private func post(_ code: Int, down: Bool, _ flags: CGEventFlags, _ text: UniChar? = nil) {
    let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(code), keyDown: down)!
    event.flags = flags
    if var text { event.keyboardSetUnicodeString(stringLength: 1, unicodeString: &text) }
    event.post(tap: .cghidEventTap)
    if down { heldKeys.insert(code) } else { heldKeys.remove(code) }
    usleep(4000)
}

func keyDown(_ code: Int) throws { try requireFront(); post(code, down: true, []) }
func keyUp(_ code: Int) { post(code, down: false, []) }
func key(_ code: Int, _ flags: CGEventFlags = [], times: Int = 1) throws {
    for _ in 0..<times {
        try requireFront()
        post(code, down: true, flags)
        post(code, down: false, flags)
        if times > 1 { pump(0.02) }
    }
}
func type(_ text: String) throws {
    for character in text.utf16 {
        try requireFront()
        post(0, down: true, [], character)
        post(0, down: false, [], character)
    }
    pump(0.15)
}

func mouse(_ type: CGEventType, _ point: CGPoint, _ button: CGMouseButton = .left) throws {
    try requireFront()
    let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: button)!
    event.flags = []
    if type != .mouseMoved { event.setIntegerValueField(.mouseEventClickState, value: 1) }
    event.post(tap: .cghidEventTap)
    if type == .leftMouseDown { heldButton = point }
    if type == .leftMouseUp { heldButton = nil }
    usleep(8000)
}
func move(_ x: CGFloat, _ y: CGFloat) throws { try mouse(.mouseMoved, CGPoint(x: x, y: y)); pump(0.05) }
func click(_ x: CGFloat, _ y: CGFloat) throws {
    let point = CGPoint(x: x, y: y)
    try mouse(.mouseMoved, point)
    try mouse(.leftMouseDown, point)
    try mouse(.leftMouseUp, point)
    pump(0.1)
}
func rightClick(_ x: CGFloat, _ y: CGFloat) throws {
    try mouse(.rightMouseDown, CGPoint(x: x, y: y), .right)
    try mouse(.rightMouseUp, CGPoint(x: x, y: y), .right)
    pump(0.1)
}
func drag(_ a: CGPoint, _ b: CGPoint, release: Bool = true) throws {
    try mouse(.mouseMoved, a)
    try mouse(.leftMouseDown, a)
    for step in 1...8 {
        let t = CGFloat(step) / 8
        try mouse(.leftMouseDragged, CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
    }
    if release { try mouse(.leftMouseUp, b) }
    pump(0.12)
}
func drag(_ rect: CGRect, release: Bool = true) throws {
    try drag(rect.origin, CGPoint(x: rect.maxX, y: rect.maxY), release: release)
}
func pointer() -> CGPoint { CGEvent(source: nil)!.location }

func releaseInput() {
    for code in heldKeys { post(code, down: false, []) }
    if let point = heldButton {
        CGEvent(mouseEventSource: source, mouseType: .leftMouseUp, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
        heldButton = nil
    }
}

// MARK: Nab

let shortcut: CGEventFlags = [.maskCommand, .maskShift]
var app: Process?

func overlays() -> Int {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    return list.count {
        $0[kCGWindowOwnerPID as String] as? pid_t == app?.processIdentifier && $0[kCGWindowLayer as String] as? Int == 1000
    }
}

/// The frame of a normal window of our Nab, in top-left points.
func nabWindow(_ title: String) -> CGRect? {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    let window = list.first {
        $0[kCGWindowOwnerPID as String] as? pid_t == app?.processIdentifier && $0[kCGWindowName as String] as? String == title
    }
    return (window?[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }
}

let testCopy = "com.mafiefa.nab.verify"
private let testStorage = URL.applicationSupportDirectory.appending(path: testCopy)

/// No settings and no pictures from the scenario before.
private func forgetEverything() {
    let defaults = Process()
    defaults.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
    defaults.arguments = ["delete", testCopy]
    defaults.standardError = FileHandle.nullDevice // it complains when there is nothing to delete
    try? defaults.run()
    defaults.waitUntilExit()
    try? FileManager.default.removeItem(at: testStorage)
}

/// The title of the window of our Nab that has the keyboard.
func keyWindowTitle() -> String? {
    guard let window = value(AXUIElementCreateApplication(app!.processIdentifier), "AXFocusedWindow") else { return nil }
    return value(window as! AXUIElement, "AXTitle") as? String
}

/// Whether our Nab gets a Dock icon and its own menus: `.regular` with them, `.accessory` without.
func policyBecomes(_ policy: NSApplication.ActivationPolicy) -> Bool {
    waitUntil(2) { NSRunningApplication(processIdentifier: app!.processIdentifier)?.activationPolicy == policy } != nil
}

/// Opens Nab the way Spotlight, the Finder and the Dock do.
func reopenNab() async throws {
    let opened = try await NSWorkspace.shared.openApplication(at: state.appendingPathComponent("Nab.app"), configuration: .init())
    guard opened.processIdentifier == app?.processIdentifier else {
        opened.terminate()
        throw Abort("macOS started a second Nab instead of opening the running one again")
    }
}

/// What our Nab saved, oldest first.
func savedPictures() -> [URL] {
    let files = (try? FileManager.default.contentsOfDirectory(at: testStorage.appending(path: "Screenshots"), includingPropertiesForKeys: nil)) ?? []
    return files.filter { $0.pathExtension == "png" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
}

// MARK: Menu

func value(_ element: AXUIElement, _ name: String) -> AnyObject? {
    var result: CFTypeRef?
    AXUIElementCopyAttributeValue(element, name as CFString, &result)
    return result
}
func children(_ element: AXUIElement) -> [AXUIElement] { value(element, "AXChildren") as? [AXUIElement] ?? [] }
func press(_ element: AXUIElement) { DispatchQueue.global().async { AXUIElementPerformAction(element, kAXPressAction as CFString) } }

func menuBarItem() throws -> AXUIElement {
    let process = AXUIElementCreateApplication(app!.processIdentifier)
    guard let bar = value(process, "AXExtrasMenuBar"), let item = children(bar as! AXUIElement).first else {
        throw Abort("Nab has no menu bar item")
    }
    return item
}
func hasMenuBarItem() -> Bool { (try? menuBarItem()) != nil }
func openMenu(_ item: AXUIElement) -> [String] {
    func titles() -> [String] { children(item).first.map(children)?.compactMap { value($0, "AXTitle") as? String }.filter { !$0.isEmpty } ?? [] }
    press(item)
    _ = waitUntil(2) { !titles().isEmpty }
    pump(0.2)
    return titles()
}
func choose(_ title: String) throws {
    let item = try menuBarItem()
    _ = openMenu(item)
    guard let entry = children(item).first.map(children)?.first(where: { value($0, "AXTitle") as? String == title }) else {
        throw Abort("the menu has no \(title)")
    }
    press(entry)
}

enum Start {
    /// Knows Nab, so no onboarding window opens and takes the keyboard.
    case known
    case new
    /// As the last run of Nab left it.
    case again
}

func launchApp(_ start: Start = .known, settle: Double = 1.2, arguments: [String] = []) throws {
    if start != .again { forgetEverything() }
    if start == .known {
        CFPreferencesSetAppValue("onboarding" as CFString, "done" as CFString, testCopy as CFString)
        CFPreferencesAppSynchronize(testCopy as CFString)
    }
    let process = Process()
    process.executableURL = state.appendingPathComponent("Nab.app/Contents/MacOS/Nab")
    process.arguments = arguments
    try process.run()
    app = process
    try "\(process.processIdentifier)".write(to: state.appendingPathComponent("app.pid"), atomically: true, encoding: .utf8)
    pump(settle) // its first capture warms up
}

func stopApp() {
    if let app, app.isRunning {
        app.terminate()
        kill(app.processIdentifier, SIGCONT) // failedCopy may have been cut short while it was paused
        app.waitUntilExit()
    }
    app = nil
    try? FileManager.default.removeItem(at: state.appendingPathComponent("app.pid"))
}

/// When `open` last pressed the shortcut, and when it first saw the overlay.
var pressedAt = 0.0, overlayAt = 0.0

/// Presses ⇧⌘X and waits for the overlay. Returns the milliseconds it took.
@discardableResult
func open() throws -> Int {
    strangersInStill = try strangers()
    pressedAt = CACurrentMediaTime()
    try key(kVK_ANSI_X, shortcut)
    guard let time = waitUntil(2, { overlays() > 0 }) else { throw Abort("⇧⌘X did not open the overlay") }
    overlayAt = CACurrentMediaTime()
    strangersInStill += try strangers()
    pump(0.05)
    return Int(time)
}

func closes(_ what: String) { check(waitUntil(2) { overlays() == 0 } != nil, what) }

/// Runs `action` and returns the picture it puts on the clipboard, or nil if it puts none.
func copied(within limit: Double = 1.5, by action: () throws -> Void) rethrows -> CGImage? {
    let before = pasteboard.changeCount
    try action()
    guard waitUntil(limit, { pasteboard.changeCount != before }) != nil else { return nil }
    pump(0.1)
    return pasted()
}
