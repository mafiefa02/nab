import AppKit
import ScreenCaptureKit

enum Alerts {
    static func permissionNeeded() {
        CGRequestScreenCaptureAccess()
        let alert = NSAlert()
        alert.messageText = "Cuplik needs Screen Recording permission"
        alert.informativeText = """
            Turn on Cuplik in System Settings, under Privacy & Security > Screen & System Audio Recording. \
            Then quit Cuplik and open it again.
            """
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Not Now")
        guard run(alert) == .alertFirstButtonReturn else { return }
        NSWorkspace.shared.open(
            URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
        )
    }

    static func captureFailed(_ error: any Error) {
        if (error as? SCStreamError)?.code == .userDeclined { return permissionNeeded() }
        show("Could not capture the screen", error.localizedDescription)
    }

    static func show(_ message: String, _ detail: String) {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = detail
        run(alert)
    }

    @discardableResult
    private static func run(_ alert: NSAlert) -> NSApplication.ModalResponse {
        NSApp.activate()
        return alert.runModal()
    }
}
