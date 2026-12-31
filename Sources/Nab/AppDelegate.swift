import AppKit
import Carbon.HIToolbox

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var hotKey: HotKey?

    private lazy var controller: CaptureController = CaptureController { [weak self] in self?.statusItem.confirmCopy() }
    private lazy var statusItem: StatusItem = StatusItem(
        onCapture: { [weak self] in self?.controller.toggle() },
        claimShortcut: { [weak self] in self?.claimShortcut() ?? false }
    )

    func applicationDidFinishLaunching(_ notification: Notification) {
        _ = claimShortcut()
        _ = statusItem
        controller.warmUp()
    }

    private func claimShortcut() -> Bool {
        if hotKey == nil {
            hotKey = HotKey(keyCode: kVK_ANSI_X, modifiers: cmdKey | shiftKey) { [weak self] in
                self?.controller.toggle()
            }
        }
        return hotKey != nil
    }
}
