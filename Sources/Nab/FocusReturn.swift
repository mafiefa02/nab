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

    /// Left to itself, macOS may pick a different app.
    func giveBack() {
        guard NSApp.isActive, let previous, !previous.isTerminated else { return }
        NSApp.yieldActivation(to: previous)
        previous.activate(from: .current)
    }
}
