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
    fileprivate let sources: [CGWindowID: SCWindow]

    func display(at point: CGPoint) -> FrozenDisplay {
        displays.first { NSMouseInRect(point, $0.frame, false) }
            ?? displays.min { point.distance(to: point.clamped(to: $0.frame)) < point.distance(to: point.clamped(to: $1.frame)) }!
    }

    /// The front-most window under the pointer, unless the menu bar or the Dock is there.
    func window(at point: CGPoint) -> Window? {
        let display = display(at: point)
        guard let window = stack.window(at: point) else { return nil }
        let isFullScreen = window.frame.contains(display.frame)
        return isFullScreen || display.visibleFrame.contains(point) ? window : nil
    }
}

enum ScreenFreezer {
    struct NoDisplay: LocalizedError {
        let errorDescription: String? = "No display is available to capture."
    }

    static func freeze() async throws -> FrozenScreen {
        let stack = WindowStack.onScreen(primaryHeight: NSScreen.screens.first?.frame.height ?? 0)
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)

        // Our own menu can still be fading out when Capture Area is chosen from it.
        let ownMenus = content.windows.filter {
            $0.owningApplication?.processID == getpid()
                && $0.windowLayer == Int(CGWindowLevelForKey(.popUpMenuWindow))
        }

        let captures = NSScreen.screens.compactMap { screen -> Task<FrozenDisplay, any Error>? in
            guard let display = content.displays.first(where: { $0.displayID == screen.cgDirectDisplayID })
            else { return nil }
            let filter = SCContentFilter(display: display, excludingWindows: ownMenus)
            let (frame, visibleFrame) = (screen.frame, screen.visibleFrame)
            return Task {
                let scale = CGFloat(filter.pointPixelScale)
                let image = try await capture(filter, size: frame.size, scale: scale)
                return FrozenDisplay(frame: frame, visibleFrame: visibleFrame, scale: scale, image: image)
            }
        }

        var displays: [FrozenDisplay] = []
        for capture in captures {
            displays.append(try await capture.value)
        }
        guard !displays.isEmpty else { throw NoDisplay() }
        let sources = Dictionary(content.windows.map { ($0.windowID, $0) }, uniquingKeysWith: { first, _ in first })
        return FrozenScreen(displays: displays, stack: stack, sources: sources)
    }

    /// The part of a window that is on `display`, on its own and with clear corners.
    /// Falls back to the still when the window can no longer be captured.
    static func picture(of window: Window, on display: FrozenDisplay, in screen: FrozenScreen) async -> Picture? {
        guard let selection = Selection(window.frame, on: display.frame, scale: display.scale) else { return nil }
        let still = Picture(cropping: display, to: selection)
        guard let source = screen.sources[window.id],
              let image = try? await capture(
                  SCContentFilter(desktopIndependentWindow: source), size: window.frame.size, scale: display.scale
              )
        else { return still }

        let left = ((window.frame.minX - display.frame.minX) * display.scale).rounded()
        let top = ((display.frame.maxY - window.frame.maxY) * display.scale).rounded()
        guard let visible = image.cropping(to: selection.pixels.offsetBy(dx: -left, dy: -top)) else { return still }
        return Picture(image: visible, rect: selection.rect, display: display)
    }

    private static func capture(_ filter: SCContentFilter, size: CGSize, scale: CGFloat) async throws -> CGImage {
        let configuration = SCStreamConfiguration()
        configuration.width = Int((size.width * scale).rounded())
        configuration.height = Int((size.height * scale).rounded())
        configuration.captureResolution = .best
        configuration.showsCursor = false
        configuration.ignoreShadowsSingleWindow = true
        configuration.includeChildWindows = true
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
    }
}
