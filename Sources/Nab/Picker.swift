import AppKit
import Carbon.HIToolbox

/// Chooses what to capture: a window, a dragged area or a whole display.
final class Picker: StageInput {
    enum Target {
        case area(Selection, FrozenDisplay)
        case window(Window, FrozenDisplay)
    }

    private let screen: FrozenScreen
    private let stage: Stage
    private let onPick: (Target) -> Void

    private var pointer = NSEvent.mouseLocation
    private var press: Press?
    private var highlighted: Window?
    /// The window whose own picture is on show, or was tried.
    private var previewed: Window?
    private var isPreviewing = false

    /// `press` carries over a drag that began in the editor.
    init(_ screen: FrozenScreen, on stage: Stage, press: Press? = nil, onPick: @escaping (Target) -> Void) {
        self.screen = screen
        self.stage = stage
        self.press = press
        self.onPick = onPick
        if press == nil { hover() } else { showArea() }
    }

    let holdsWork = false
    var isPressed: Bool { press != nil }

    func press(at point: CGPoint) {
        // Without a move event first, the highlight belongs to the old place.
        // A pointer that has not moved keeps what Tab chose.
        if point.distance(to: pointer) >= 1 {
            pointer = point
            hover()
        }
        press = Press(at: point)
    }

    func move(to point: CGPoint) {
        guard point != pointer else { return }
        pointer = point
        if press == nil {
            hover()
        } else {
            press?.move(to: point)
            showArea()
        }
    }

    func release(at point: CGPoint) {
        guard press != nil else { return }
        move(to: point)
        if press?.isDrag == true {
            finishArea()
        } else {
            press = nil
            pickHighlighted()
        }
    }

    func cancelPress() {
        press = nil
        hover()
    }

    func keyDown(_ event: NSEvent) {
        let shift = event.modifierFlags.contains(.shift)
        switch Int(event.keyCode) {
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if shift {
                pickDisplay()
            } else if press?.isDrag == true {
                finishArea()
            } else {
                pickHighlighted()
            }
        case kVK_Tab where press == nil:
            highlight(screen.stack.next(after: highlighted, backwards: shift))
        default: break
        }
    }

    func command(_ event: NSEvent) -> Bool { true }

    private func hover() {
        highlight(screen.window(at: pointer))
    }

    private func highlight(_ window: Window?) {
        if let window, window == highlighted { return }
        highlighted = window
        previewed = nil
        let isFullScreen = window.map { window in screen.displays.contains { window.frame.contains($0.frame) } } ?? false
        stage.highlight(window?.frame, cornerRadius: isFullScreen ? 0 : 16)
        preview()
    }

    /// Shows the highlighted window's own picture once it arrives, so a covered window is seen whole.
    /// One capture at a time: racing over many windows only ever leaves the last one to do.
    private func preview() {
        guard !isPreviewing else { return }
        isPreviewing = true
        Task { [weak self, screen] in
            while let window = self?.windowToPreview {
                let pictures = await ScreenFreezer.pictures(of: window, in: screen)
                self?.show(pictures, of: window)
            }
            self?.isPreviewing = false
        }
    }

    private var windowToPreview: Window? { highlighted == previewed || isDone ? nil : highlighted }

    private func show(_ pictures: [Picture], of window: Window) {
        guard window == highlighted, !isDone else { return }
        previewed = window
        for picture in pictures { stage.overlay(for: picture.display).view.show(picture) }
    }

    /// Something was picked or cancelled, so the stage is no longer ours to draw on.
    private var isDone: Bool { stage.input !== self }

    private func area(of press: Press) -> (Selection, FrozenDisplay)? {
        let display = screen.display(at: press.start)
        return Selection(from: press.start, to: press.current, on: display.frame, scale: display.scale)
            .map { ($0, display) }
    }

    private func showArea() {
        guard let press, press.isDrag else { return }
        highlighted = nil
        guard let (selection, display) = area(of: press) else { return stage.highlight(nil) }
        stage.highlight(selection.rect.offsetBy(dx: display.frame.minX, dy: display.frame.minY))
        stage.overlay(for: display).view.showSize(of: selection, near: press.current)
    }

    private func finishArea() {
        guard let press else { return }
        self.press = nil
        if let (selection, display) = area(of: press) {
            onPick(.area(selection, display))
        } else {
            hover()
        }
    }

    private func pickHighlighted() {
        guard let highlighted else { return }
        // A window across two displays is edited on the one that shows most of it.
        let display = screen.displays.max {
            $0.frame.intersection(highlighted.frame).area < $1.frame.intersection(highlighted.frame).area
        }
        if let display { onPick(.window(highlighted, display)) }
    }

    private func pickDisplay() {
        let display = screen.display(at: pointer)
        if let selection = Selection(display.frame, on: display.frame, scale: display.scale) {
            onPick(.area(selection, display))
        }
    }
}
