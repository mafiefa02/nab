import AppKit
import ScreenCaptureKit

struct FrozenDisplay {
    let frame: CGRect
    let scale: CGFloat
    let image: CGImage
}

enum ScreenFreezer {
    struct NoDisplay: LocalizedError {
        let errorDescription: String? = "No display is available to capture."
    }

    static func freeze() async throws -> [FrozenDisplay] {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)

        // Our own menu can still be fading out when Capture Area is chosen from it.
        let ownMenus = content.windows.filter {
            $0.owningApplication?.processID == getpid()
                && $0.windowLayer == Int(CGWindowLevelForKey(.popUpMenuWindow))
        }

        let captures = NSScreen.screens.compactMap { screen -> Task<FrozenDisplay, any Error>? in
            guard let display = content.displays.first(where: { $0.displayID == screen.cgDirectDisplayID })
            else { return nil }
            let filter = SCContentFilter(display: display, excludingWindows: ownMenus)
            let frame = screen.frame
            return Task { try await capture(filter, frame: frame) }
        }
        guard !captures.isEmpty else { throw NoDisplay() }

        var frozen: [FrozenDisplay] = []
        for capture in captures {
            frozen.append(try await capture.value)
        }
        return frozen
    }

    private static func capture(_ filter: SCContentFilter, frame: CGRect) async throws -> FrozenDisplay {
        let scale = CGFloat(filter.pointPixelScale)
        let configuration = SCStreamConfiguration()
        configuration.width = Int((frame.width * scale).rounded())
        configuration.height = Int((frame.height * scale).rounded())
        configuration.showsCursor = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        return FrozenDisplay(frame: frame, scale: scale, image: image)
    }
}
