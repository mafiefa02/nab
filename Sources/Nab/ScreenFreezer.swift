import AppKit
import ScreenCaptureKit

struct FrozenDisplay {
    /// Global AppKit coordinates.
    let frame: CGRect
    /// The part not covered by the menu bar and the Dock.
    let visibleFrame: CGRect
    let scale: CGFloat
    let image: CGImage
}

extension [FrozenDisplay] {
    func showingMost(of window: CGRect) -> FrozenDisplay? {
        self.max { $0.frame.intersection(window).area < $1.frame.intersection(window).area }
    }
}

/// Everything known about the screen at the moment the shortcut was pressed.
struct FrozenScreen {
    let displays: [FrozenDisplay]
    let stack: WindowStack
    let windows: WindowPictures

    func display(at point: CGPoint) -> FrozenDisplay {
        let frame = displays.map(\.frame).display(at: point)
        return displays.first { $0.frame == frame } ?? displays[0]
    }

    /// The front-most window under the pointer, unless the menu bar or the Dock is there.
    func window(at point: CGPoint) -> Window? {
        let display = display(at: point)
        guard let window = stack.window(at: point) else { return nil }
        let isFullScreen = window.frame.contains(display.frame)
        return isFullScreen || display.visibleFrame.holds(point) ? window : nil
    }

    /// The parts of a window on each display it touches, on their own and with clear corners.
    /// A moment after the shortcut, they may still have to come.
    func pictures(of window: Window) async -> [Picture] { await windows.pictures(of: window) }
}

/// Every window's own picture, so a covered window can be shown whole as it was at the shortcut.
/// macOS takes one after the other, so the order decides how close to the still each one is: front to back.
final class WindowPictures {
    /// Two are done sooner than one by one, and more are not.
    /// What was asked for cannot be taken back, and would hold up the next still.
    private static let atOnce = 2

    private var waiting: [(window: CGWindowID, take: () async -> [Picture])] = []
    private var taken: [CGWindowID: [Picture]] = [:]
    /// Who waits for each window that is still to come.
    private var callers: [CGWindowID: [CheckedContinuation<[Picture], Never>]] = [:]

    func add(_ window: Window, _ take: @escaping () async -> [Picture]) {
        waiting.append((window.id, take))
        callers[window.id] = []
    }

    func start() {
        for _ in 0..<Self.atOnce { takeNext() }
    }

    /// Nothing more is asked of macOS, and whoever waits gets nothing.
    func cancel() {
        waiting = []
        for caller in callers.values.joined() { caller.resume(returning: []) }
        callers = [:]
    }

    /// Takes the window next if its turn has not come, because someone is looking at it.
    func pictures(of window: Window) async -> [Picture] {
        if let pictures = taken[window.id] { return pictures }
        guard callers[window.id] != nil else { return [] }
        if let index = waiting.firstIndex(where: { $0.window == window.id }) { waiting.insert(waiting.remove(at: index), at: 0) }
        return await withCheckedContinuation { callers[window.id]?.append($0) }
    }

    private func takeNext() {
        guard !waiting.isEmpty else { return }
        let (window, take) = waiting.removeFirst()
        // At once, or the request would wait until the overlay is built.
        Task.immediate {
            let pictures = await take()
            taken[window] = pictures
            for caller in callers.removeValue(forKey: window) ?? [] { caller.resume(returning: pictures) }
            takeNext()
        }
    }
}

enum ScreenFreezer {
    private struct WindowGone: Error {}

    struct NoDisplay: LocalizedError {
        let errorDescription: String? = "No display is available to capture."
    }

    /// Takes the still. The windows' own pictures wait for `WindowPictures.start`, so nothing can hold up the still.
    static func freeze() async throws -> FrozenScreen {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let stack = WindowStack.onScreen(
            primaryHeight: NSScreen.screens.first?.frame.height ?? 0,
            visibleFrames: Dictionary(NSScreen.screens.map { ($0.frame, $0.visibleFrame) }, uniquingKeysWith: { first, _ in first })
        )
        let ownMenus = content.windows.filter {
            WindowStack.isOwnMenu(layer: $0.windowLayer, pid: $0.owningApplication?.processID)
        }

        let captures = NSScreen.screens.compactMap { screen -> Task<FrozenDisplay, any Error>? in
            guard let display = content.displays.first(where: { $0.displayID == screen.cgDirectDisplayID })
            else { return nil }
            let filter = SCContentFilter(display: display, excludingWindows: ownMenus)
            let (frame, visibleFrame) = (screen.frame, screen.visibleFrame)
            return Task {
                let scale = CGFloat(filter.pointPixelScale)
                let image = try await capture(
                    filter, pixels: Selection.pixels(of: frame, on: frame, scale: scale).size
                )
                return FrozenDisplay(frame: frame, visibleFrame: visibleFrame, scale: scale, image: image)
            }
        }

        var displays: [FrozenDisplay] = []
        for capture in captures {
            displays.append(try await capture.value)
        }
        guard !displays.isEmpty else { throw NoDisplay() }

        let sources = Dictionary(content.windows.map { ($0.windowID, $0) }, uniquingKeysWith: { first, _ in first })
        let windows = WindowPictures()
        for window in stack.windows {
            windows.add(window) { [displays] in
                await pictures(of: window, on: displays) { pixels in
                    guard let source = sources[window.id] else { throw WindowGone() }
                    return try await capture(SCContentFilter(desktopIndependentWindow: source), pixels: pixels)
                }
            }
        }
        return FrozenScreen(displays: displays, stack: stack, windows: windows)
    }

    /// A window's part on each display it touches: all from the still, or all from its own picture, so they are one moment.
    /// `capture` takes the window alone, in as many pixels as it is given. It is asked only once.
    static func pictures(
        of window: Window, on displays: [FrozenDisplay], capture: (CGSize) async throws -> CGImage
    ) async -> [Picture] {
        func whole(on display: FrozenDisplay) -> CGRect {
            Selection.pixels(of: window.frame, on: display.frame, scale: display.scale)
        }
        let parts = displays.compactMap { display in
            Selection(window.frame, on: display.frame, scale: display.scale).map { (display: display, selection: $0) }
        }
        // An app draws its window for the display that shows most of it. For the others, macOS scales that.
        guard let main = parts.map(\.display).showingMost(of: window.frame) else { return [] }
        guard let own = try? await capture(whole(on: main).size) else {
            // For a covered window, the still has the one in front of it.
            return window.isCovered ? [] : parts.compactMap { Picture(cropping: $0.display, to: $0.selection) }
        }
        if !window.isCovered, WindowShape(own)?.isSolidUpToRoundCorners == true {
            let cuts = parts.compactMap { Picture(cropping: $0.display, to: $0.selection, shapedBy: own, whole: whole(on: $0.display)) }
            if cuts.count == parts.count { return cuts }
        }
        return parts.compactMap { display, selection in
            let whole = whole(on: display)
            return own.scaled(to: whole.size)?.cropping(to: selection.pixels.offsetBy(dx: -whole.minX, dy: -whole.minY))
                .map { Picture(image: $0, rect: selection.rect, display: display) }
        }
    }

    private static func capture(_ filter: SCContentFilter, pixels: CGSize) async throws -> CGImage {
        let configuration = SCStreamConfiguration()
        configuration.width = Int(pixels.width)
        configuration.height = Int(pixels.height)
        configuration.captureResolution = .best
        configuration.showsCursor = false
        // On macOS 27 this also leaves shadows out of the still, where one would fall on the window beside it.
        configuration.ignoreShadowsSingleWindow = true
        configuration.includeChildWindows = true
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
    }
}
