import AppKit
import Carbon.HIToolbox

final class CaptureController {
    private enum Session {
        case idle
        case freezing(Task<Void, Never>)
        case selecting([SelectionOverlay])
    }

    private var session = Session.idle {
        didSet {
            // While freezing there is no window yet to receive Escape.
            if case .freezing = session {
                escape = HotKey(keyCode: kVK_Escape) { [weak self] in self?.end() }
            } else {
                escape = nil
            }
        }
    }
    private var escape: HotKey?
    private let onCopied: () -> Void

    init(onCopied: @escaping () -> Void) {
        self.onCopied = onCopied
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil
        )
    }

    /// The first capture after launch is several times slower than the rest.
    func warmUp() {
        guard CGPreflightScreenCaptureAccess() else { return }
        Task { _ = try? await ScreenFreezer.freeze() }
    }

    func toggle() {
        guard NSApp.modalWindow == nil else { return }
        switch session {
        case .idle: start()
        case .freezing: break
        case .selecting: end()
        }
    }

    private func start() {
        guard CGPreflightScreenCaptureAccess() else {
            Alerts.permissionNeeded()
            return
        }
        session = .freezing(Task {
            do {
                let displays = try await ScreenFreezer.freeze()
                guard !Task.isCancelled else { return }
                select(on: displays)
            } catch {
                guard !Task.isCancelled else { return }
                end()
                Alerts.captureFailed(error)
            }
        })
    }

    private func select(on displays: [FrozenDisplay]) {
        let overlays = displays.map { display in
            SelectionOverlay(display: display) { [weak self] in self?.finish($0, on: display) }
        }
        session = .selecting(overlays)
        for overlay in overlays { overlay.orderFrontRegardless() }
        let pointed = overlays.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }
        (pointed ?? overlays.first)?.makeKey()
        NSCursor.crosshair.set()
    }

    private func finish(_ selection: Selection?, on display: FrozenDisplay) {
        end()
        guard let selection else { return }
        do {
            guard let area = display.image.cropping(to: selection.pixels) else { throw Clipboard.WriteFailed() }
            try Clipboard.write(area, scale: display.scale)
            onCopied()
        } catch {
            Alerts.captureFailed(error)
        }
    }

    private func end() {
        switch session {
        case .idle: break
        case .freezing(let task): task.cancel()
        case .selecting(let overlays): for overlay in overlays { overlay.orderOut(nil) }
        }
        session = .idle
    }

    @objc private func screensChanged() { end() }
}
