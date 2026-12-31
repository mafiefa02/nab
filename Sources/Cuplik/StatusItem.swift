import AppKit
import ServiceManagement

final class StatusItem: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let loginItem = NSMenuItem(title: "Launch at Login", action: #selector(toggleLogin), keyEquivalent: "")
    private let shortcutNote = NSMenuItem(title: "⇧⌘X is used by another app", action: nil, keyEquivalent: "")
    private let onCapture: () -> Void
    private let claimShortcut: () -> Bool
    private var restoreIcon: Task<Void, Never>?

    /// `claimShortcut` returns whether ⇧⌘X is ours. It is asked each time the menu opens.
    init(onCapture: @escaping () -> Void, claimShortcut: @escaping () -> Bool) {
        self.onCapture = onCapture
        self.claimShortcut = claimShortcut
        super.init()

        let capture = NSMenuItem(title: "Capture", action: #selector(capture), keyEquivalent: "x")
        capture.keyEquivalentModifierMask = [.command, .shift]
        let quit = NSMenuItem(title: "Quit Cuplik", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        capture.target = self
        loginItem.target = self

        let menu = NSMenu()
        menu.delegate = self
        menu.items = [capture, shortcutNote, .separator(), loginItem, .separator(), quit]
        item.menu = menu
        show(symbol: "rectangle.dashed")
    }

    func confirmCopy() {
        restoreIcon?.cancel()
        show(symbol: "checkmark")
        restoreIcon = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            show(symbol: "rectangle.dashed")
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        shortcutNote.isHidden = claimShortcut()
        loginItem.state = switch SMAppService.mainApp.status {
        case .enabled: .on
        case .requiresApproval: .mixed
        default: .off
        }
    }

    private func show(symbol: String) {
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Cuplik")
        image?.isTemplate = true
        item.button?.image = image
    }

    @objc private func capture() { onCapture() }

    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            switch service.status {
            case .enabled: try service.unregister()
            case .requiresApproval: SMAppService.openSystemSettingsLoginItems()
            default: try service.register()
            }
        } catch {
            Alerts.show("Could not change Launch at Login", error.localizedDescription)
        }
    }
}
