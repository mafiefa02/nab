import AppKit
import CryptoKit

let pasteboard = NSPasteboard.general

/// Listed by macOS next to plain text, sometimes unreadable, and made again from the plain text on its own.
private let derivedFromText = "public.utf16-external-plain-text"

/// The whole clipboard: every item, every type, in order.
struct Snapshot: Codable {
    struct Entry: Codable { let type: String; let data: Data }
    let items: [[Entry]]

    static func current() throws -> Snapshot {
        Snapshot(items: try (pasteboard.pasteboardItems ?? []).map { item in
            try item.types.compactMap { type in
                if type.rawValue == derivedFromText, item.types.contains(.string) { return nil }
                guard let data = item.data(forType: type) else {
                    throw Abort("the clipboard holds \(type.rawValue), which cannot be read back. Copy some plain text first.")
                }
                return Entry(type: type.rawValue, data: data)
            }
        })
    }

    func save(to file: URL) throws {
        let data = try PropertyListEncoder().encode(self)
        let draft = file.appendingPathExtension("part")
        guard FileManager.default.createFile(atPath: draft.path, contents: data, attributes: [.posixPermissions: 0o600])
        else { throw Abort("could not write \(draft.path)") }
        guard rename(draft.path, file.path) == 0 else { throw Abort("could not write \(file.path)") }
    }

    func put() throws {
        pasteboard.clearContents()
        guard !items.isEmpty else { return }
        let copies = items.map { entries in
            let item = NSPasteboardItem()
            for entry in entries { item.setData(entry.data, forType: .init(entry.type)) }
            return item
        }
        guard pasteboard.writeObjects(copies) else { throw Abort("could not write the clipboard") }
    }

    /// Restores a saved clipboard and deletes the file only once it is really back.
    static func restore(from file: URL) throws {
        let saved = try PropertyListDecoder().decode(Snapshot.self, from: Data(contentsOf: file))
        try saved.put()
        guard try current().digest == saved.digest else {
            throw Abort("the restored clipboard differs from the saved one. The copy is still in \(file.path)")
        }
        try FileManager.default.removeItem(at: file)
    }

    var digest: String {
        var hash = SHA256()
        for (index, item) in items.enumerated() {
            for entry in item {
                hash.update(data: Data("\(index)|\(entry.type)|\(entry.data.count)|".utf8))
                hash.update(data: entry.data)
            }
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Several items with several types each, for prove-restore.
    static func sample() -> Snapshot {
        let image = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 30, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        )!
        func entry(_ type: String, _ data: Data?) -> Entry { Entry(type: type, data: data ?? Data()) }
        return Snapshot(items: [
            [entry("public.utf8-plain-text", Data("Sample text é 日本".utf8)), entry("public.html", Data("<b>Sample</b>".utf8)),
             entry("public.rtf", Data("{\\rtf1 Sample}".utf8))],
            [entry("public.png", image.representation(using: .png, properties: [:])), entry("public.tiff", image.tiffRepresentation)],
            [entry("com.example.cuplik-verify", Data((0..<5000).map { UInt8($0 % 251) })), entry("public.utf8-plain-text", Data("third".utf8))],
        ])
    }
}
