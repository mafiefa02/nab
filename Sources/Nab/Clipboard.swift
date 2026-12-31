import AppKit
import ImageIO
import UniformTypeIdentifiers

enum Clipboard {
    struct WriteFailed: LocalizedError {
        let errorDescription: String? = "The picture could not be put on the clipboard."
    }

    static func write(_ image: CGImage, scale: CGFloat) throws {
        let data = NSMutableData()
        // The DPI makes a 2x capture paste at the size it had on screen.
        let properties = [kCGImagePropertyDPIWidth: 72 * scale, kCGImagePropertyDPIHeight: 72 * scale]
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        else { throw WriteFailed() }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw WriteFailed() }

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        guard pasteboard.setData(data as Data, forType: .png) else { throw WriteFailed() }
    }
}
