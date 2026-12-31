import AppKit
import ImageIO
import UniformTypeIdentifiers

enum Clipboard {
    struct WriteFailed: LocalizedError {
        let errorDescription: String? = "The picture could not be put on the clipboard."
    }

    static func png(_ image: CGImage, scale: CGFloat) throws -> Data {
        let data = NSMutableData()
        // The DPI makes a 2x capture paste at the size it had on screen.
        let properties = [kCGImagePropertyDPIWidth: 72 * scale, kCGImagePropertyDPIHeight: 72 * scale]
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        else { throw WriteFailed() }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw WriteFailed() }
        return data as Data
    }

    static func write(_ png: Data) throws {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        guard pasteboard.setData(png, forType: .png) else { throw WriteFailed() }
    }
}
