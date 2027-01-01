import AppKit
import Carbon.HIToolbox
import ScreenCaptureKit

private struct CropFailed: LocalizedError {
    let errorDescription: String? = "That part of the screen could not be read. Try again."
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
    private var layout: [DisplayShape] = []
    private let onCopied: (Data) -> Void
    private let onEnded: () -> Void
    private let onAccessNeeded: () -> Void

    /// `onEnded` comes after every session, once the screen is clear. After it, `onCopied` gets the PNG
    /// that is on the clipboard, or `onAccessNeeded` says that macOS does not let us see the screen.
    init(onCopied: @escaping (Data) -> Void, onEnded: @escaping () -> Void, onAccessNeeded: @escaping () -> Void) {
        self.onCopied = onCopied
        self.onEnded = onEnded
        self.onAccessNeeded = onAccessNeeded
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil
        )
    }

    var isCapturing: Bool {
        if case .idle = session { false } else { true }
    }

    /// The first capture after launch is several times slower than the rest.
    func warmUp() {
        Task {
            // Without access, a capture would make macOS ask for it.
            guard await ScreenAccess.check() else { return }
            _ = try? await ScreenFreezer.freeze()
        }
    }

    func toggle() {
        guard NSApp.modalWindow == nil else { return }
        switch session {
        case .idle: freeze()
        case .freezing: break
        case .selecting, .capturingWindow: end()
        // The work stays. This only brings the keyboard back if another app took it.
        case .editing(_, let editor): editor.takeKeyboard()
        }
    }

    private func freeze() {
        layout = DisplayShape.current
        session = .freezing(Task {
            let isAllowed = await ScreenAccess.check()
            guard !Task.isCancelled else { return }
            guard isAllowed else {
                end()
                onAccessNeeded()
                return
            }
            do {
                let screen = try await ScreenFreezer.freeze()
                guard !Task.isCancelled else { return }
                select(from: screen, on: Stage(screen) { self.end() })
            } catch SCStreamError.userDeclined {
                guard !Task.isCancelled else { return }
                ScreenAccess.forget()
                end()
                onAccessNeeded()
            } catch {
                guard !Task.isCancelled else { return }
                end()
                Alerts.captureFailed(error)
            }
        })
    }

    private func select(from screen: FrozenScreen, on stage: Stage, continuing press: Press? = nil) {
        let picker = Picker(screen, on: stage, press: press) { [weak self] target in
            stage.stopMoving()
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
            var picture: Picture?
            for part in screen.pictures(of: window) {
                if let part = await part.value, part.display.frame == display.frame { picture = part }
            }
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
        guard case .editing(let stage, let editor) = session else { return }
        // Hidden first, because writing a large picture takes a moment. The session ends only once it worked.
        stage.hide()
        do {
            guard let image = Markup.render(picture, marks: marks) else { throw Clipboard.WriteFailed() }
            let png = try Clipboard.png(image, scale: picture.scale)
            try Clipboard.write(png)
            end()
            onCopied(png)
        } catch {
            Alerts.show("Could not copy the screenshot", "Your marks are still there. Try again.")
            // A display may have gone while the alert was up, which ends the session.
            guard case .editing = session else { return }
            stage.show()
            editor.takeKeyboard()
        }
    }

    private func end() {
        switch session {
        case .idle: return
        case .freezing(let task): task.cancel()
        case .selecting(let stage, _), .editing(let stage, _): stage.close()
        case .capturingWindow(let stage, let task):
            task.cancel()
            stage.close()
        }
        session = .idle
        onEnded()
    }

    // This also fires for harmless changes, such as the Dock moving.
    @objc private func screensChanged() {
        if !layout.stillStands(in: DisplayShape.current) { end() }
    }
}
