import AppKit
import Carbon.HIToolbox

final class CaptureController {
    private enum Session {
        case idle
        case freezing(Task<Void, Never>)
        case selecting(Stage, Picker)
        case capturingWindow(Stage, Task<Void, Never>)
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
        case .idle: freeze()
        case .freezing: break
        case .selecting, .capturingWindow: end()
        }
    }

    private func freeze() {
        guard CGPreflightScreenCaptureAccess() else {
            Alerts.permissionNeeded()
            return
        }
        session = .freezing(Task {
            do {
                let screen = try await ScreenFreezer.freeze()
                guard !Task.isCancelled else { return }
                select(from: screen, on: Stage(screen) { self.end() })
            } catch {
                guard !Task.isCancelled else { return }
                end()
                Alerts.captureFailed(error)
            }
        })
    }

    private func select(from screen: FrozenScreen, on stage: Stage) {
        let picker = Picker(screen, on: stage) { [weak self] target in
            switch target {
            case .area(let selection, let display):
                self?.edit(Picture(cropping: display, to: selection), of: screen, on: stage)
            case .window(let window, let display):
                self?.capture(window, on: display, of: screen, on: stage)
            }
        }
        stage.input = picker
        session = .selecting(stage, picker)
    }

    private func capture(_ window: Window, on display: FrozenDisplay, of screen: FrozenScreen, on stage: Stage) {
        stage.input = nil
        session = .capturingWindow(stage, Task {
            let picture = await ScreenFreezer.picture(of: window, on: display, in: screen)
            guard !Task.isCancelled else { return }
            edit(picture, of: screen, on: stage)
        })
    }

    private func edit(_ picture: Picture?, of screen: FrozenScreen, on stage: Stage) {
        end()
        do {
            guard let picture else { throw Clipboard.WriteFailed() }
            try Clipboard.write(picture.image, scale: picture.scale)
            onCopied()
        } catch {
            Alerts.captureFailed(error)
        }
    }

    private func end() {
        switch session {
        case .idle: break
        case .freezing(let task): task.cancel()
        case .selecting(let stage, _): stage.close()
        case .capturingWindow(let stage, let task):
            task.cancel()
            stage.close()
        }
        session = .idle
    }

    @objc private func screensChanged() { end() }
}
