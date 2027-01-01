import AppKit
import AVFoundation
import Carbon.HIToolbox
import ScreenCaptureKit

/// Without the last points at the top right, where macOS shows its recording dot above every app.
private let display = CGRect(x: 0, y: 0, width: W - 60, height: H)

/// The cover hides the menu bar and the Dock in the still. The windows are below it, so Nab shows their own pictures when they are
/// pointed at.
private func withWindows(_ body: (_ middle: NSWindow, _ edge: NSWindow, _ full: NSWindow) async throws -> Void) async throws {
    let full = backdrop(level: .normal, frame: screen.frame)
    (full.contentView as? Pattern)?.dark = true
    let edge = testWindow("Edge", NSRect(x: 0, y: 180, width: 380, height: 360), .systemIndigo)
    let middle = testWindow("Middle", NSRect(x: 460, y: 240, width: 460, height: 320), .white)
    defer { for window in [full, edge, middle] { window.orderOut(nil) } }
    full.orderOut(nil)
    pump(0.3)
    try await body(middle, edge, full)
}

/// Every state of the indicator, on a light and on a dark desktop.
func look(_ arguments: [String]) async throws {
    try launchApp(arguments: arguments)
    let suffix = arguments.isEmpty ? "" : "-contrast"
    try await withWindows { middle, edge, full in
        for dark in arguments.isEmpty ? [false, true] : [true] {
            setDark(dark)
            (middle.contentView as? Fill)?.color = dark ? NSColor(white: 0.12, alpha: 1) : .white
            middle.contentView?.needsDisplay = true
            pump(0.2)
            let name = "look\(suffix)-\(dark ? "dark" : "light")"
            func shoot(_ what: String, _ region: CGRect = display) async throws {
                pump(0.6)
                try await save("\(name)-\(what)", region)
            }
            let m = frame(middle), e = frame(edge)
            try move(W / 2, 5)
            try open()
            try await shoot("no-target")
            try move(m.midX, m.midY)
            try await shoot("window")
            try move(e.midX, e.midY)
            try await shoot("window-at-edge")
            try drag(selection, release: false)
            try await shoot("drag")
            try mouse(.leftMouseUp, at(selection.maxX, selection.maxY))
            try await shoot("editor")
            try key(kVK_Escape)
            closes("closed")
            try open()
            try drag(at(0, 200), at(2, 500), release: false)
            try await shoot("thin-drag", CGRect(x: 0, y: 150, width: 300, height: 400))
            try key(kVK_Escape)
            try mouse(.leftMouseUp, at(2, 500))
            closes("closed")
        }
        full.orderFrontRegardless()
        pump(0.3)
        try move(W / 2, H / 2)
        try open()
        pump(0.6)
        try await save("look\(suffix)-full-screen", display)
        try key(kVK_Escape)
        closes("closed")
    }
}

/// Films the overlay as it opens: over a usual window without and with Reduce Motion, and over windows with other corners.
func recordEntrance() async throws {
    try await withWindows { middle, _, _ in
        let content = middle.contentRect(forFrameRect: middle.frame)
        /// White, without a title bar, so that its corners are as round as we say.
        func bare(radius: CGFloat) -> NSWindow {
            let window = NSWindow(contentRect: content, styleMask: .borderless, backing: .buffered, defer: false)
            window.animationBehavior = .none
            window.isReleasedWhenClosed = false
            window.isOpaque = false
            window.backgroundColor = .clear
            let view = NSView()
            view.wantsLayer = true
            view.layer?.backgroundColor = .white
            view.layer?.cornerRadius = radius
            view.layer?.cornerCurve = .continuous
            window.contentView = view
            return window
        }
        let square = bare(radius: 0), round = bare(radius: 30)
        defer { for window in [square, round] { window.orderOut(nil) } }
        let films: [(String, NSWindow, [String])] = [
            ("entrance", middle, []), ("entrance-reduced", middle, ["--reduce-motion"]),
            ("entrance-square", square, []), ("entrance-round", round, []),
        ]
        for (name, window, arguments) in films {
            middle.orderOut(nil)
            window.orderFrontRegardless()
            stopApp()
            try launchApp(arguments: arguments)
            try move(frame(window).midX, frame(window).midY)
            try await film(name, of: display, guests: strangers) {
                pump(0.4)
                try open()
                pump(1)
                try key(kVK_Escape)
                closes("closed")
                pump(0.2)
            }
            window.orderOut(nil)
        }
    }
}

/// Keeps the film only if `guests`, which lists the windows that are not ours, found none in the region all the while.
func film(_ name: String, of display: CGRect, guests list: @escaping () throws -> [Stranger], _ body: () throws -> Void) async throws {
    let file = output.appendingPathComponent(name + ".mov")
    try? FileManager.default.removeItem(at: file)
    let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    let filter = SCContentFilter(display: content.displays.first { $0.displayID == CGMainDisplayID() }!, excludingWindows: [])
    let settings = SCStreamConfiguration()
    settings.width = Int(display.width * S)
    settings.height = Int(display.height * S)
    settings.sourceRect = display
    settings.minimumFrameInterval = CMTime(value: 1, timescale: 120)
    settings.showsCursor = true
    let stream = SCStream(filter: filter, configuration: settings, delegate: nil)
    let recording = SCRecordingOutputConfiguration()
    recording.outputURL = file
    recording.outputFileType = .mov
    let delegate = FilmDelegate(), film = SCRecordingOutput(configuration: recording, delegate: delegate)
    try stream.addRecordingOutput(film)
    var guests: [Stranger] = []
    let watch = Timer(timeInterval: 0.02, repeats: true) { _ in
        MainActor.assumeIsolated { guests += ((try? list()) ?? [Stranger(owner: "something in front of our cover", frame: display)]).filter { $0.frame.intersects(display) } }
    }
    RunLoop.main.add(watch, forMode: .common)
    try await stream.startCapture()
    do { try body() } catch {
        try? await stream.stopCapture()
        try? FileManager.default.removeItem(at: file)
        throw error
    }
    try await stream.stopCapture()
    _ = waitUntil(3) { delegate.isDone }
    watch.invalidate()
    if let guest = guests.first {
        try? FileManager.default.removeItem(at: file)
        return check(false, "\(name) not saved: \(guest.owner) is in the film")
    }
    check(FileManager.default.fileExists(atPath: file.path), "\(name) is filmed")
}

nonisolated private final class FilmDelegate: NSObject, SCRecordingOutputDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    var isDone: Bool { lock.withLock { done } }
    func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) { lock.withLock { done = true } }
    func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: any Error) { lock.withLock { done = true } }
}
