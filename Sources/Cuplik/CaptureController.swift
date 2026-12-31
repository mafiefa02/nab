import AppKit
import Carbon.HIToolbox

private struct CropFailed: LocalizedError {
    let errorDescription: String? = "That part of the screen could not be read."
}

final class CaptureController {
    private enum Session {
        case idle
        case freezing(Task<Void, Never>)
        case selecting(Stage, Picker)
        case capturingWindow(Stage, Task<Void, Never>)
        case editing(Stage, Editor)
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
        // The work stays. This only brings the keyboard back if another app took it.
        case .editing(let stage, _): stage.takeKeyboard()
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

    private func select(from screen: FrozenScreen, on stage: Stage, continuing press: Press? = nil) {
        let picker = Picker(screen, on: stage, press: press) { [weak self] target in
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
        guard let picture else {
            end()
            Alerts.captureFailed(CropFailed())
            return
        }
        let editor = Editor(
            picture, on: stage,
            onCopy: { [weak self] in self?.copy(picture, marks: $0) },
            onReselect: { [weak self] press in
                guard let self, case .editing(_, let editor) = session else { return }
                editor.close()
                select(from: screen, on: stage, continuing: press)
            }
        )
        stage.input = editor
        session = .editing(stage, editor)
    }

    private func copy(_ picture: Picture, marks: [Mark]) {
        end()
        do {
            guard let image = Markup.render(picture, marks: marks) else { throw Clipboard.WriteFailed() }
            try Clipboard.write(image, scale: picture.scale)
            onCopied()
        } catch {
            Alerts.captureFailed(error)
        }
    }

    private func end() {
        switch session {
        case .idle: break
        case .freezing(let task): task.cancel()
        case .selecting(let stage, _), .editing(let stage, _): stage.close()
        case .capturingWindow(let stage, let task):
            task.cancel()
            stage.close()
        }
        session = .idle
    }

    @objc private func screensChanged() { end() }
}
