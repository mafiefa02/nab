import AppKit

/// Gives the keyboard back to the app that had it before Nab.
final class FocusReturn {
    private var previous: NSRunningApplication?

    init() {
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(appLeft), name: NSWorkspace.didDeactivateApplicationNotification, object: nil
        )
    }

    @objc private func appLeft(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app != .current else { return }
        previous = app
    }

    /// Call while a window closes. Does nothing if another one is still open.
    func giveBack() {
        if NSApp.windows.count(where: { $0.isVisible && $0.styleMask.contains(.titled) }) <= 1 { bringBack() }
    }

    /// Left to itself, macOS may pick a different app.
    func bringBack() {
        guard NSApp.isActive, let previous, !previous.isTerminated else { return }
        NSApp.yieldActivation(to: previous)
        previous.activate(from: .current)
    }
}
