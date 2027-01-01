import CoreGraphics
import Foundation

nonisolated struct Window: Equatable {
    let id: CGWindowID
    /// Global AppKit coordinates.
    let frame: CGRect
    /// Whether anything is in front of a part of it, so the still cannot show it whole.
    var isCovered = false
}

/// The normal windows on screen, front to back.
nonisolated struct WindowStack {
    private static let smallestSide: CGFloat = 40

    let windows: [Window]

    init(windows: [Window]) { self.windows = windows }

    /// Reads the live window list. `primaryHeight` is the height of the display with the menu bar.
    static func onScreen(primaryHeight: CGFloat) -> WindowStack {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        return WindowStack(list: list as? [[CFString: Any]] ?? [], primaryHeight: primaryHeight)
    }

    init(list: [[CFString: Any]], primaryHeight: CGFloat) {
        var windows: [Window] = [], inFront: [CGRect] = []
        for info in list {
            // The pointer is a window too, but no picture has it.
            guard let layer = info[kCGWindowLayer] as? Int, layer != Int(CGWindowLevelForKey(.cursorWindow)),
                  info[kCGWindowAlpha] as? Double ?? 1 > 0.01,
                  let id = info[kCGWindowNumber] as? CGWindowID,
                  let bounds = info[kCGWindowBounds] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds)
            else { continue }
            if layer == 0, min(frame.width, frame.height) >= Self.smallestSide {
                windows.append(Window(
                    id: id, frame: Self.appKitFrame(frame, primaryHeight: primaryHeight),
                    isCovered: inFront.contains { $0.intersects(frame) }
                ))
            }
            inFront.append(frame)
        }
        self.init(windows: windows)
    }

    /// Window frames are measured down from the top of the primary display, AppKit measures up from its bottom.
    static func appKitFrame(_ frame: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: frame.minX, y: primaryHeight - frame.maxY, width: frame.width, height: frame.height)
    }

    func window(at point: CGPoint) -> Window? {
        windows.first { $0.frame.holds(point) }
    }

    func next(after current: Window?, backwards: Bool) -> Window? {
        guard !windows.isEmpty else { return nil }
        guard let current, let index = windows.firstIndex(of: current) else {
            return backwards ? windows.last : windows.first
        }
        return windows[(index + (backwards ? windows.count - 1 : 1)) % windows.count]
    }
}
