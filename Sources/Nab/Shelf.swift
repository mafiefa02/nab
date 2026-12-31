import Foundation
import ImageIO
import UniformTypeIdentifiers

/// One saved picture. Its file name holds everything known about it.
nonisolated struct Shot: Hashable, Identifiable, Sendable {
    let width: Int
    let height: Int
    private let milliseconds: Int
    private let random: UInt64

    var id: Self { self }
    var taken: Date { Date(timeIntervalSince1970: Double(milliseconds) / 1000) }

    var name: String {
        let hex = String(random, radix: 16)
        return "nab-\(milliseconds)-\(width)x\(height)-" + String(repeating: "0", count: 16 - hex.count) + hex
    }

    init(taken: Date, width: Int, height: Int) {
        self.width = width
        self.height = height
        milliseconds = max(0, Int((taken.timeIntervalSince1970 * 1000).rounded()))
        random = .random(in: .min ... .max)
    }

    /// Nil for any name that this app would not write itself.
    init?(name: some StringProtocol) {
        let name = String(name)
        guard let parts = name.wholeMatch(of: /nab-([0-9]+)-([0-9]+)x([0-9]+)-([0-9a-f]{16})/)?.output,
              let milliseconds = Int(parts.1), let width = Int(parts.2), let height = Int(parts.3),
              let random = UInt64(parts.4, radix: 16), width > 0, height > 0
        else { return nil }
        self.width = width
        self.height = height
        self.milliseconds = milliseconds
        self.random = random
        guard self.name == name else { return nil }
    }

    static func isOlder(_ a: Shot, _ b: Shot) -> Bool {
        (a.milliseconds, a.random) < (b.milliseconds, b.random)
    }
}

/// How long pictures stay.
nonisolated enum Keep: String, CaseIterable, Sendable {
    case nothing, day, week, month

    /// What the user chose in Settings.
    static var chosen: Keep {
        get { UserDefaults.standard.string(forKey: "keep").flatMap(Keep.init) ?? .month }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "keep") }
    }

    func allows(_ shot: Shot, at now: Date) -> Bool {
        let days: Double = switch self {
        case .nothing: -.infinity
        case .day: 1
        case .week: 7
        case .month: 30
        }
        return now.timeIntervalSince(shot.taken) <= days * 86_400
    }
}

/// The saved pictures. Nothing else writes to or deletes from the folder.
actor Shelf {
    nonisolated enum Outcome: Sendable {
        case saved(Shot)
        case notKept
        case diskFull
        case failed(any Error)
    }

    /// Why new pictures are not being saved.
    nonisolated enum Trouble: Equatable, Sendable {
        case diskFull
        case failed(String)
    }

    nonisolated struct NotAPicture: LocalizedError {
        let errorDescription: String? = "The screenshot could not be read."
    }

    nonisolated static let spareSpace = 1_000_000_000

    nonisolated let folder: URL
    private(set) var keep: Keep
    private let byteLimit: Int
    private let freeSpace: @Sendable (URL) -> Int?
    private var lastFailure: String?
    private nonisolated var thumbnails: URL { folder.appending(path: "Thumbnails", directoryHint: .isDirectory) }

    /// Touches nothing yet. The first use clears what is too old and what a crash left behind.
    init(
        folder: URL, keep: Keep, byteLimit: Int = 500_000_000,
        freeSpace: @escaping @Sendable (URL) -> Int? = Shelf.freeSpace
    ) {
        self.folder = folder
        self.keep = keep
        self.byteLimit = byteLimit
        self.freeSpace = freeSpace
    }

    /// Each bundle identifier has its own, so a test copy or a bare build never touches the real app's pictures.
    nonisolated static func defaultFolder(bundleIdentifier: String? = Bundle.main.bundleIdentifier) -> URL {
        .applicationSupportDirectory.appending(path: "\(bundleIdentifier ?? "nab-without-bundle")/Screenshots", directoryHint: .isDirectory)
    }

    nonisolated static func freeSpace(at url: URL) -> Int? {
        var url = url
        url.removeAllCachedResourceValues()
        return try? url.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity
    }

    func save(_ png: Data, now: Date = .now) -> Outcome {
        guard keep != .nothing else { return .notKept }
        do {
            let shot = try Self.shot(of: png, taken: now)
            try prepareFolders()
            guard hasRoom(for: png.count) else { return .diskFull }
            try write(png, to: file(of: shot))
            _ = makeThumbnail(of: shot, from: png)
            tidy(at: now, sparing: shot)
            lastFailure = nil
            return .saved(shot)
        } catch {
            lastFailure = error.localizedDescription
            return .failed(error)
        }
    }

    /// Newest first.
    func shots(now: Date = .now) -> [Shot] {
        tidy(at: now)
    }

    func trouble() -> Trouble? {
        if keep == .nothing { return nil }
        return hasRoom(for: 0) ? lastFailure.map(Trouble.failed) : .diskFull
    }

    /// How many pictures `change(to:)` would delete.
    func count(losing keep: Keep, now: Date = .now) -> Int {
        shots(now: now).count { !keep.allows($0, at: now) }
    }

    /// Tries every shot, then throws the first error. A shot that is already gone is not an error.
    func delete(_ shots: [Shot]) throws {
        var failure: (any Error)?
        for shot in shots {
            do { try remove(shot) } catch { failure = failure ?? error }
        }
        if let failure { throw failure }
    }

    func change(to keep: Keep, now: Date = .now) {
        self.keep = keep
        tidy(at: now)
    }

    nonisolated func file(of shot: Shot) -> URL {
        folder.appending(path: shot.name + ".png")
    }

    /// Nil when the picture itself is gone or cannot be read.
    func thumbnail(of shot: Shot) -> CGImage? {
        let size = Thumbnail.size(width: shot.width, height: shot.height)
        if let data = try? Data(contentsOf: thumbnailFile(of: shot)), let image = Thumbnail.decode(data),
           image.width == size.width, image.height == size.height { return image }
        guard let png = try? Data(contentsOf: file(of: shot)) else { return nil }
        try? prepareFolders()
        return makeThumbnail(of: shot, from: png)
    }

    // MARK: - Files

    private static func shot(of png: Data, taken: Date) throws -> Shot {
        guard let source = CGImageSourceCreateWithData(png as CFData, nil),
              CGImageSourceGetType(source) as String? == UTType.png.identifier,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, width > 0,
              let height = properties[kCGImagePropertyPixelHeight] as? Int, height > 0
        else { throw NotAPicture() }
        return Shot(taken: taken, width: width, height: height)
    }

    private func hasRoom(for bytes: Int) -> Bool {
        // The folder may not exist before the first save.
        guard let free = freeSpace(folder) ?? freeSpace(.homeDirectory) else { return true }
        return free - bytes >= Self.spareSpace
    }

    private func thumbnailFile(of shot: Shot) -> URL {
        thumbnails.appending(path: shot.name + ".heic")
    }

    private func makeThumbnail(of shot: Shot, from png: Data) -> CGImage? {
        guard let heic = Thumbnail.encode(png) else { return nil }
        try? write(heic, to: thumbnailFile(of: shot))
        return Thumbnail.decode(heic)
    }

    private func prepareFolders() throws {
        for url in [folder, thumbnails] {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        }
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var url = folder
        try url.setResourceValues(values)
    }

    private func write(_ data: Data, to url: URL) throws {
        let partial = url.appendingPathExtension("partial")
        let descriptor = open(partial.path, O_WRONLY | O_CREAT | O_EXCL, 0o400)
        guard descriptor >= 0 else { throw Self.posixError() }
        do {
            let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
            try handle.write(contentsOf: data)
            try handle.synchronize()
            try handle.close()
            guard rename(partial.path, url.path) == 0 else { throw Self.posixError() }
        } catch {
            unlink(partial.path)
            throw error
        }
    }

    /// The picture goes first. If the app stops here, `tidy` finds the thumbnail without a picture.
    private func remove(_ shot: Shot) throws {
        try remove(file(of: shot))
        try remove(thumbnailFile(of: shot))
    }

    private func remove(_ url: URL) throws {
        guard unlink(url.path) == 0 || errno == ENOENT else { throw Self.posixError() }
    }

    private static func posixError() -> POSIXError {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }

    /// Clears leftovers, applies the limits, and gives what remains, newest first.
    @discardableResult
    private func tidy(at now: Date, sparing saved: Shot? = nil) -> [Shot] {
        guard let pictures = sizes(in: folder, ending: ".png") else { return [] }
        var small = sizes(in: thumbnails, ending: ".heic") ?? [:]
        for shot in small.keys where pictures[shot] == nil {
            try? remove(thumbnailFile(of: shot))
            small[shot] = nil
        }
        var total = pictures.values.reduce(0, +) + small.values.reduce(0, +)
        var kept: [Shot] = []
        for shot in pictures.keys.sorted(by: Shot.isOlder) {
            let goes = shot != saved && (total > byteLimit || !keep.allows(shot, at: now))
            if goes, (try? remove(file(of: shot))) != nil {
                try? remove(thumbnailFile(of: shot))
                total -= pictures[shot, default: 0] + small[shot, default: 0]
            } else {
                kept.append(shot)
            }
        }
        return kept.reversed()
    }

    /// The size of each of our files, after removing partial ones. Nil if the folder cannot be read.
    private func sizes(in folder: URL, ending: String) -> [Shot: Int]? {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey]
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))
        else { return nil }
        var sizes: [Shot: Int] = [:]
        for file in files {
            let name = file.lastPathComponent, partial = ending + ".partial"
            if name.hasSuffix(partial), Shot(name: name.dropLast(partial.count)) != nil {
                try? remove(file)
            } else if name.hasSuffix(ending), let shot = Shot(name: name.dropLast(ending.count)),
                      let values = try? file.resourceValues(forKeys: keys), values.isRegularFile == true {
                sizes[shot] = values.fileSize ?? 0
            }
        }
        return sizes
    }
}
