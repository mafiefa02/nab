import Foundation
import ImageIO
import UniformTypeIdentifiers

nonisolated enum Thumbnail {
    static let longSide = 480

    /// Never larger than the picture, and never thinner than one pixel.
    static func size(width: Int, height: Int) -> (width: Int, height: Int) {
        let scale = min(1, Double(longSide) / Double(max(width, height)))
        return (max(1, Int((Double(width) * scale).rounded())), max(1, Int((Double(height) * scale).rounded())))
    }

    /// HEIC, because it is small and keeps clear corners.
    static func encode(_ png: Data) -> Data? {
        guard let picture = decode(png) else { return nil }
        let size = size(width: picture.width, height: picture.height)
        guard let context = CGContext(
            data: nil, width: size.width, height: size.height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.displayP3)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        context.draw(picture, in: CGRect(x: 0, y: 0, width: size.width, height: size.height))

        let data = NSMutableData()
        guard let small = context.makeImage(),
              let destination = CGImageDestinationCreateWithData(data, UTType.heic.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, small, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    /// A picture from disk, made smaller on the way in when it is longer than `longSide`.
    @concurrent static func load(_ file: URL, longSide: Int) async -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: longSide,
            kCGImageSourceShouldCacheImmediately: true,
        ] as CFDictionary)
    }

    static func decode(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }
}
