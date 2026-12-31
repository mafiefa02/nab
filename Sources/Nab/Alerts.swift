import AppKit

enum Alerts {
    static func captureFailed(_ error: any Error) {
        show("Could not capture the screen", error.localizedDescription)
    }

    static func show(_ message: String, _ detail: String) {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = detail
        NSApp.activate()
        alert.runModal()
    }
}
