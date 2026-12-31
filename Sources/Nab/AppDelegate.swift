import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var hotKey: HotKey?
    private let shelf = Shelf(folder: Shelf.defaultFolder(), keep: .chosen)

    private lazy var controller: CaptureController = CaptureController { [weak self] in self?.keep($0) }
    private lazy var statusItem: StatusItem = StatusItem(
        onCapture: { [weak self] in self?.controller.toggle() },
        claimShortcut: { [weak self] in self?.claimShortcut() ?? false }
    )

    func applicationDidFinishLaunching(_ notification: Notification) {
        _ = claimShortcut()
        _ = statusItem
        controller.warmUp()
        clearOldPictures()
    }

    private func claimShortcut() -> Bool {
        if hotKey == nil {
            let shortcut = Shortcut.current
            hotKey = HotKey(keyCode: shortcut.keyCode, modifiers: shortcut.carbonModifiers) { [weak self] in
                self?.controller.toggle()
            }
        }
        return hotKey != nil
    }

    private func keep(_ png: Data) {
        statusItem.confirmCopy()
        Task { _ = await shelf.save(png) }
    }

    /// Now and every hour, so pictures go on time even when nothing is captured.
    private func clearOldPictures() {
        Task {
            while true {
                _ = await shelf.shots()
                try? await Task.sleep(for: .seconds(3600), tolerance: .seconds(600))
            }
        }
    }
}
