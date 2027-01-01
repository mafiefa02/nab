import CoreGraphics
import Foundation

nonisolated struct Window: Equatable {
    let id: CGWindowID
    /// Global AppKit coordinates.
    let frame: CGRect
    /// Whether the still cannot show it whole and alone, because something is in front of it or it is fading in or out.
    var isCovered = false
}

/// The normal windows on screen, front to back.
nonisolated struct WindowStack {
    private static let smallestSide: CGFloat = 40

    let windows: [Window]

    init(windows: [Window]) { self.windows = windows }

    /// Reads the live window list. `primaryHeight` is the height of the display with the menu bar.
    /// `visibleFrames` are the parts of the displays beside the menu bar and the Dock, by display frame.
    static func onScreen(primaryHeight: CGFloat, visibleFrames: [CGRect: CGRect]) -> WindowStack {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        return WindowStack(list: list as? [[CFString: Any]] ?? [], primaryHeight: primaryHeight, visibleFrames: visibleFrames)
    }

    init(list: [[CFString: Any]], primaryHeight: CGFloat, visibleFrames: [CGRect: CGRect] = [:]) {
        var windows: [Window] = [], inFront: [CGRect] = []
        for info in list {
            // The pointer is a window too, but no picture has it.
            guard let layer = info[kCGWindowLayer] as? Int, layer != Int(CGWindowLevelForKey(.cursorWindow)),
                  case let alpha = info[kCGWindowAlpha] as? Double ?? 1, alpha > 0.01,
                  let id = info[kCGWindowNumber] as? CGWindowID,
                  let bounds = info[kCGWindowBounds] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds).map({ Self.appKitFrame($0, primaryHeight: primaryHeight) })
            else { continue }
            // Our own menu can still be fading out when Capture is chosen from it. The still leaves it out.
            if Self.isOwnMenu(layer: layer, pid: info[kCGWindowOwnerPID] as? pid_t) { continue }
            if layer == 0, min(frame.width, frame.height) >= Self.smallestSide {
                windows.append(Window(
                    id: id, frame: frame, isCovered: alpha < 1 || inFront.contains { $0.intersects(frame) }
                ))
            }
            if layer == Int(CGWindowLevelForKey(.dockWindow)), let visible = visibleFrames[frame] {
                inFront += Self.dock(on: frame, beside: visible)
            } else {
                inFront.append(frame)
            }
        }
        self.init(windows: windows)
    }

    static func isOwnMenu(layer: Int, pid: pid_t?) -> Bool {
        pid == getpid() && layer == Int(CGWindowLevelForKey(.popUpMenuWindow))
    }

    /// Where the Dock is. Its window is as large as the display and clear around the Dock.
    /// A Dock that hides itself takes no room, so while it shows, it can be anywhere.
    private static func dock(on display: CGRect, beside visible: CGRect) -> [CGRect] {
        let strips = [
            CGRect(x: display.minX, y: display.minY, width: display.width, height: visible.minY - display.minY),
            CGRect(x: display.minX, y: display.minY, width: visible.minX - display.minX, height: display.height),
            CGRect(x: visible.maxX, y: display.minY, width: display.maxX - visible.maxX, height: display.height),
        ].filter { !$0.isEmpty }
        return strips.isEmpty ? [display] : strips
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
