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

/// Everything known about the screen at the moment the shortcut was pressed.
struct FrozenScreen {
    let displays: [FrozenDisplay]
    let stack: WindowStack
    fileprivate let windows: WindowPictures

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
    /// A moment after the shortcut, some of them are still to come.
    func pictures(of window: Window) -> [WindowPictures.Part] { windows.parts[window.id] ?? [] }
}

/// Every window's own picture, asked for with the still, so a covered window can be shown whole as it was then.
final class WindowPictures {
    typealias Part = Task<Picture?, Never>

    /// More at once is not faster. What was asked for cannot be taken back, and would hold up the next still.
    private static let atOnce = 2

    fileprivate private(set) var parts: [CGWindowID: [Part]] = [:]
    private var queue: [Part] = []

    /// macOS takes one picture after the other, so the order of these calls decides how close to the still each one is.
    fileprivate func add(_ window: Window, _ take: @escaping () async -> Picture?) {
        let before = queue.dropLast(Self.atOnce - 1).last
        let part = Part {
            _ = await before?.value
            return Task.isCancelled ? nil : await take()
        }
        queue.append(part)
        parts[window.id, default: []].append(part)
    }

    isolated deinit {
        for part in queue { part.cancel() }
    }
}

enum ScreenFreezer {
    struct NoDisplay: LocalizedError {
        let errorDescription: String? = "No display is available to capture."
    }

    static func freeze() async throws -> FrozenScreen {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let stack = WindowStack.onScreen(primaryHeight: NSScreen.screens.first?.frame.height ?? 0)

        // Our own menu can still be fading out when Capture is chosen from it.
        let ownMenus = content.windows.filter {
            $0.owningApplication?.processID == getpid()
                && $0.windowLayer == Int(CGWindowLevelForKey(.popUpMenuWindow))
        }

        let stills = NSScreen.screens.compactMap { screen -> (frame: CGRect, scale: CGFloat, still: Task<FrozenDisplay, any Error>)? in
            guard let display = content.displays.first(where: { $0.displayID == screen.cgDirectDisplayID })
            else { return nil }
            let filter = SCContentFilter(display: display, excludingWindows: ownMenus)
            let (frame, visibleFrame) = (screen.frame, screen.visibleFrame)
            let scale = CGFloat(filter.pointPixelScale)
            return (frame, scale, Task {
                let image = try await capture(
                    filter, pixels: Selection.pixels(of: frame, on: frame, scale: scale).size
                )
                return FrozenDisplay(frame: frame, visibleFrame: visibleFrame, scale: scale, image: image)
            })
        }

        let sources = Dictionary(content.windows.map { ($0.windowID, $0) }, uniquingKeysWith: { first, _ in first })
        let windows = WindowPictures()
        for window in stack.windows {
            for (frame, scale, still) in stills {
                guard let selection = Selection(window.frame, on: frame, scale: scale) else { continue }
                let whole = Selection.pixels(of: window.frame, on: frame, scale: scale)
                windows.add(window) {
                    var image: CGImage?
                    if let source = sources[window.id] {
                        image = try? await capture(SCContentFilter(desktopIndependentWindow: source), pixels: whole.size)
                    }
                    guard let display = try? await still.value else { return nil }
                    // A window that macOS could not capture is cut from the still.
                    guard let visible = image?.cropping(to: selection.pixels.offsetBy(dx: -whole.minX, dy: -whole.minY))
                    else { return Picture(cropping: display, to: selection) }
                    let own = Picture(image: visible, rect: selection.rect, display: display)
                    return window.isCovered ? own : Picture(cropping: display, to: selection, shapedBy: visible) ?? own
                }
            }
        }

        var displays: [FrozenDisplay] = []
        for (_, _, still) in stills {
            displays.append(try await still.value)
        }
        guard !displays.isEmpty else { throw NoDisplay() }
        return FrozenScreen(displays: displays, stack: stack, windows: windows)
    }

    private static func capture(_ filter: SCContentFilter, pixels: CGSize) async throws -> CGImage {
        let configuration = SCStreamConfiguration()
        configuration.width = Int(pixels.width)
        configuration.height = Int(pixels.height)
        configuration.captureResolution = .best
        configuration.showsCursor = false
        configuration.ignoreShadowsSingleWindow = true
        configuration.includeChildWindows = true
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
    }
}
