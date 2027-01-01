import AppKit
import SwiftUI

/// The made-up desktop of `showcase`. Nothing in it is a real person, company or product.

// MARK: Wallpaper

/// One picture for the floor and the cover, so that no edge shows where one ends and the other begins.
/// A little noise hides the steps between the colours, which would show as rings on the dimmed screen.
private let wallpaper: CGImage = {
    let (width, height) = (Int(W * S), Int(H * S))
    let top: SIMD3<Float> = [185, 196, 221], bottom: SIMD3<Float> = [141, 156, 196], warm: SIMD3<Float> = [232, 211, 214]
    var pixels = [UInt8](repeating: 255, count: width * height * 4), random: UInt32 = 1
    for y in 0..<height {
        for x in 0..<width {
            let across = Float(x) / Float(width), down = Float(y) / Float(height)
            let near = max(0, 1 - hypot(across - 0.12, (down - 0.92) * Float(height) / Float(width)) / 0.75)
            let base = top + (bottom - top) * ((across + down) / 2)
            let colour = base + (warm - base) * (0.9 * near * near * (3 - 2 * near))
            random = random &* 1_664_525 &+ 1_013_904_223 // the same noise every time
            let noise = Float(random >> 8) / Float(1 << 24)
            for channel in 0..<3 { pixels[(y * width + x) * 4 + channel] = UInt8(colour[channel] + noise) }
        }
    }
    return CGImage(
        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
        provider: CGDataProvider(data: Data(pixels) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent
    )!
}()

/// The part of the wallpaper behind this window, with an opening through which the windows below can be seen.
final class Wallpaper: NSView {
    private let opening: CGRect?
    init(opening: CGRect? = nil) {
        self.opening = opening
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext, let window else { return }
        context.draw(wallpaper, in: CGRect(x: -window.frame.minX, y: -window.frame.minY, width: W, height: H))
        if let opening { context.clear(opening) }
    }
}

// MARK: Windows

/// A normal window with made-up content. Always light, whatever the Mac is set to.
final class StagedWindow: NSWindow {
    var onPaste: (() -> Void)?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard let onPaste, event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "v" else {
            return super.performKeyEquivalent(with: event)
        }
        onPaste()
        return true
    }
}

/// Where the things worth a mark are, in points from the top left of their window, with its title bar.
var spots: [String: CGRect] = [:]

private extension View {
    func spot(_ name: String) -> some View {
        onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { spots[name] = $0 }
    }
}

/// `frame` is in top-left points and includes the title bar.
func stagedWindow(_ title: String, _ frame: CGRect, _ content: some View) -> StagedWindow {
    let window = StagedWindow(
        contentRect: .zero, styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false
    )
    window.title = title
    window.appearance = NSAppearance(named: .aqua)
    window.animationBehavior = .none
    window.isReleasedWhenClosed = false
    let view = NSHostingView(rootView: content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(.white))
    view.sizingOptions = []
    window.contentView = view
    window.setFrame(CGRect(x: frame.minX, y: H - frame.maxY, width: frame.width, height: frame.height), display: true)
    return window
}

final class Scene {
    /// What was pasted into the notes.
    @Observable final class Note { var picture: CGImage? }

    let note = Note()
    let report, notes, checklist: StagedWindow
    /// Front to back. Each overlaps the next, so the pointer can go from one to the other without crossing the desktop.
    /// There it would meet the floor, which Nab takes for a window as large as the display.
    var windows: [StagedWindow] { [checklist, notes, report] }

    /// Drawn for 1440x900 and centred on a larger display.
    static let size = CGSize(width: 1440, height: 900)

    init() {
        let origin = CGPoint(x: ((W - Self.size.width) / 2).rounded(), y: ((H - Self.size.height) / 2).rounded())
        func place(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
            CGRect(x: origin.x + x, y: origin.y + y, width: width, height: height)
        }
        report = stagedWindow("Weekly report", place(72, 96, 760, 578), Report())
        notes = stagedWindow("Notes", place(708, 150, 660, 660), Notes(note: note))
        checklist = stagedWindow("Release checklist", place(1064, 76, 316, 166), Checklist())
        notes.onPaste = { [note] in note.picture = pasted() }
    }

    func show() {
        for window in windows.reversed() {
            window.disableCursorRects() // or they take away the crosshair of Nab
            window.orderFrontRegardless()
        }
        notes.makeKey()
    }
    func hide() { for window in windows { window.orderOut(nil) } }

    /// The place of something in a window, in top-left screen points.
    func place(of name: String, in window: NSWindow) -> CGRect {
        spots[name]!.offsetBy(dx: window.frame.minX, dy: H - window.frame.maxY)
    }
}

private let ink = Color(red: 0.11, green: 0.12, blue: 0.15)
private let quiet = Color(red: 0.42, green: 0.45, blue: 0.51)
private let line = Color(red: 0.90, green: 0.91, blue: 0.93)
private let bar = Color(red: 0.78, green: 0.83, blue: 0.91)
private let peak = Color(red: 0.25, green: 0.45, blue: 0.78)

private struct Report: View {
    private let days: [(name: String, signUps: Int)] = [
        ("Mon", 84), ("Tue", 97), ("Wed", 91), ("Thu", 128), ("Fri", 231), ("Sat", 142), ("Sun", 91),
    ]
    private static let tallest: CGFloat = 196

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("1 to 7 June").font(.system(size: 28, weight: .bold))
            HStack(alignment: .top, spacing: 56) {
                stat("12,480", "Visits")
                stat("864", "Sign-ups").spot("sign-ups")
                stat("41%", "Came back")
            }
            .padding(.top, 24)
            Text("Sign-ups per day").font(.system(size: 17, weight: .semibold)).padding(.top, 30)
            chart.padding(.top, 8).spot("chart")
            Rectangle().fill(line).frame(height: 1).padding(.top, 20)
            HStack {
                Text("Access token").foregroundStyle(quiet)
                Spacer()
                Text("example-3f9a-71c2-b04e").font(.system(size: 18, design: .monospaced)).spot("token")
            }
            .font(.system(size: 17))
            .padding(.top, 20)
        }
        .foregroundStyle(ink)
        .padding(.horizontal, 36)
        .padding(.top, 24)
    }

    private func stat(_ number: String, _ name: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(number).font(.system(size: 32, weight: .semibold)).monospacedDigit()
            Text(name).font(.system(size: 17)).foregroundStyle(quiet)
        }
    }

    private var chart: some View {
        HStack(alignment: .bottom, spacing: 22) {
            ForEach(days, id: \.name) { day in
                VStack(spacing: 8) {
                    UnevenRoundedRectangle(topLeadingRadius: 5, topTrailingRadius: 5)
                        .fill(day.signUps == 231 ? peak : bar)
                        .frame(height: Self.tallest * CGFloat(day.signUps) / 231)
                        .spot(day.name)
                    Text(day.name).font(.system(size: 15)).foregroundStyle(quiet)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

private struct Notes: View {
    let note: Scene.Note

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Monday update").font(.system(size: 28, weight: .bold))
            Text("Sign-ups had their best day yet. Here is the report:").font(.system(size: 18))
            if let picture = note.picture {
                Image(decorative: picture, scale: S).resizable().interpolation(.high).scaledToFit()
                    .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
                    .padding(.top, 8)
            }
        }
        .foregroundStyle(ink)
        .padding(.horizontal, 32)
        .padding(.top, 24)
    }
}

private struct Checklist: View {
    private let steps = [("Write the release notes", true), ("Test on a slow network", true), ("Update the help page", false)]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(steps, id: \.0) { step, isDone in
                HStack(spacing: 12) {
                    Image(systemName: isDone ? "checkmark.circle.fill" : "circle").foregroundStyle(isDone ? peak : quiet)
                    Text(step).foregroundStyle(isDone ? quiet : ink)
                }
                .font(.system(size: 18))
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 20)
    }
}

// MARK: Keys

/// Shows a viewer which keys are pressed. It comes up after Nab froze the screen, so it is in no screenshot.
final class KeyCaption {
    private let window: NSPanel
    private let middle: CGFloat

    /// `middle` is how far from the left it is centred. It stays near the bottom of the display.
    init(middle: CGFloat) {
        self.middle = middle
        window = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.level = NSWindow.Level(NSWindow.Level.screenSaver.rawValue + 1)
        window.ignoresMouseEvents = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.animationBehavior = .none
        window.isReleasedWhenClosed = false
    }

    func show(_ keys: [String]) {
        let view = NSHostingView(rootView: Keys(keys: keys))
        let size = view.fittingSize
        window.contentView = view
        window.setFrame(CGRect(x: (middle - size.width / 2).rounded(), y: 52, width: size.width, height: size.height), display: true)
        window.alphaValue = 1
        window.orderFrontRegardless()
    }

    func fade() {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            window.animator().alphaValue = 0
        }
    }
    func hide() { window.orderOut(nil) }

    private struct Keys: View {
        let keys: [String]
        var body: some View {
            HStack(spacing: 8) {
                ForEach(keys, id: \.self) { key in
                    Text(key)
                        .font(.system(size: 26, weight: .medium))
                        .foregroundStyle(ink)
                        .frame(minWidth: 28)
                        .padding(.horizontal, 12)
                        .frame(height: 52)
                        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(.white))
                        .shadow(color: .black.opacity(0.28), radius: 6, y: 3)
                }
            }
            .padding(16)
            .environment(\.colorScheme, .light)
        }
    }
}
