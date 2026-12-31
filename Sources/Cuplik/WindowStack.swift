import CoreGraphics
import Foundation

nonisolated struct Window: Equatable {
    let id: CGWindowID
    /// Global AppKit coordinates.
    let frame: CGRect
}

/// The normal windows on screen, front to back.
nonisolated struct WindowStack {
    private static let smallestSide: CGFloat = 40

    let windows: [Window]

    init(windows: [Window]) { self.windows = windows }

    /// Reads the live window list. `primaryHeight` is the height of the display with the menu bar.
    static func onScreen(primaryHeight: CGFloat) -> WindowStack {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        let windows = (list as? [[CFString: Any]] ?? []).compactMap { info -> Window? in
            guard info[kCGWindowLayer] as? Int == 0,
                  info[kCGWindowOwnerPID] as? pid_t != getpid(),
                  info[kCGWindowAlpha] as? Double ?? 1 > 0.01,
                  let id = info[kCGWindowNumber] as? CGWindowID,
                  let bounds = info[kCGWindowBounds] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds),
                  min(frame.width, frame.height) >= smallestSide
            else { return nil }
            return Window(id: id, frame: appKitFrame(frame, primaryHeight: primaryHeight))
        }
        return WindowStack(windows: windows)
    }

    /// Window frames are measured down from the top of the primary display, AppKit measures up from its bottom.
    static func appKitFrame(_ frame: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: frame.minX, y: primaryHeight - frame.maxY, width: frame.width, height: frame.height)
    }

    func window(at point: CGPoint) -> Window? {
        windows.first { $0.frame.contains(point) }
    }

    func next(after current: Window?, backwards: Bool) -> Window? {
        guard !windows.isEmpty else { return nil }
        guard let current, let index = windows.firstIndex(of: current) else {
            return backwards ? windows.last : windows.first
        }
        return windows[(index + (backwards ? windows.count - 1 : 1)) % windows.count]
    }
}
