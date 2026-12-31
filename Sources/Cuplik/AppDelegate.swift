import AppKit
import Carbon.HIToolbox

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var hotKey: HotKey?

    private lazy var controller: CaptureController = CaptureController { [weak self] in self?.statusItem.confirmCopy() }
    private lazy var statusItem: StatusItem = StatusItem { [weak self] in self?.controller.toggle() }

    func applicationDidFinishLaunching(_ notification: Notification) {
        hotKey = HotKey(keyCode: kVK_ANSI_X, modifiers: cmdKey | shiftKey) { [weak self] in
            self?.controller.toggle()
        }
        if hotKey == nil { statusItem.showShortcutUnavailable() }
        _ = statusItem
        controller.warmUp()
    }
}
