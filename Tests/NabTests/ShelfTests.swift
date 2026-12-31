import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import Nab

/// A new folder for one test, removed with it.
private final class Place: Sendable {
    let root = FileManager.default.temporaryDirectory.appending(path: "nab-shelf-\(UUID().uuidString)")
    var folder: URL { root.appending(path: "Screenshots") }
    var thumbnails: URL { folder.appending(path: "Thumbnails") }

    init() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit {
        chmod(folder.path, 0o700)
        try? FileManager.default.removeItem(at: root)
    }

    func files(_ folder: URL) -> Set<String> {
        Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
    }

    var pictures: Set<String> { files(folder).subtracting(["Thumbnails"]) }

    func thumbnail(of shot: Shot) throws -> URL {
        let name = try #require(files(thumbnails).first { $0.hasPrefix(shot.name) })
        return thumbnails.appending(path: name)
    }

    func bytesOnDisk() throws -> Int {
        try [folder, thumbnails].flatMap { folder in files(folder).map { folder.appending(path: $0) } }
            .filter { !$0.hasDirectoryPath && $0.lastPathComponent != "Thumbnails" }
            .reduce(0) { try $0 + Data(contentsOf: $1).count }
    }
}

struct ShelfTests {
    private let place: Place
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let day: TimeInterval = 86_400

    init() throws {
        place = try Place()
    }

    private func shelf(_ keep: Keep = .week, byteLimit: Int = 500_000_000, now: Date? = nil, free: Int? = nil) async -> Shelf {
        let shelf = Shelf(folder: place.folder, keep: keep, byteLimit: byteLimit) { _ in free ?? .max }
        _ = await shelf.shots(now: now ?? start) // as at launch
        return shelf
    }

    private func context(_ width: Int, _ height: Int) throws -> CGContext {
        try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
    }

    private func png(_ image: CGImage) throws -> Data {
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    /// Red on the left half, clear on the right half.
    private func picture(_ width: Int = 60, _ height: Int = 40) throws -> Data {
        let context = try context(width, height)
        context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: max(1, width / 2), height: height))
        return try png(#require(context.makeImage()))
    }

    private func saved(_ outcome: Shelf.Outcome) throws -> Shot {
        guard case .saved(let shot) = outcome else {
            Issue.record("Not saved: \(outcome)")
            throw CancellationError()
        }
        return shot
    }

    /// Red, green, blue and alpha, from 0 to 255, with y counted from the top.
    private func pixel(_ x: Int, _ y: Int, of image: CGImage) throws -> [Int] {
        let context = try context(1, 1)
        context.draw(image, in: CGRect(x: -x, y: y + 1 - image.height, width: image.width, height: image.height))
        let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        return (0..<4).map { Int(bytes[$0]) }
    }

    @Test func aSavedPictureKeepsItsExactBytes() async throws {
        let data = try picture(60, 40), shelf = await shelf()
        let shot = try await saved(shelf.save(data, now: start))
        #expect(try Data(contentsOf: shelf.file(of: shot)) == data)
        #expect(shot.width == 60 && shot.height == 40 && shot.taken == start)
        #expect(await shelf.shots(now: start) == [shot])
    }

    @Test func aNewShelfFindsWhatAnEarlierOneSaved() async throws {
        let first = await shelf()
        let old = try await saved(first.save(picture(), now: start.addingTimeInterval(0.001)))
        let new = try await saved(first.save(picture(), now: start.addingTimeInterval(0.002)))
        #expect(await shelf().shots(now: start.addingTimeInterval(1)) == [new, old])
    }

    @Test func picturesTakenAtTheSameInstantAreBothKept() async throws {
        let shelf = await shelf()
        let first = try await saved(shelf.save(picture(10, 10), now: start))
        let second = try await saved(shelf.save(picture(10, 10), now: start))
        #expect(first != second)
        #expect(await Set(shelf.shots(now: start)) == [first, second])
    }

    @Test func keepNothingSavesNothing() async throws {
        let shelf = await shelf(.nothing)
        guard case .notKept = try await shelf.save(picture(), now: start) else { Issue.record("Kept"); return }
        #expect(place.pictures.isEmpty)
    }

    @Test(arguments: [(Keep.day, 1.0), (.week, 7), (.month, 30)])
    func picturesGoWhenTheyAreTooOld(keep: Keep, days: Double) async throws {
        let shelf = await shelf(keep)
        let shot = try await saved(shelf.save(picture(), now: start))
        #expect(await shelf.shots(now: start.addingTimeInterval(days * day - 1)) == [shot])
        #expect(await shelf.shots(now: start.addingTimeInterval(days * day + 1)).isEmpty)
        #expect(place.pictures.isEmpty && place.files(place.thumbnails).isEmpty)
    }

    @Test func theAgeLimitAppliesAtStartAndAtEachSave() async throws {
        let first = await shelf(.day)
        _ = try await saved(first.save(picture(), now: start))
        let second = await shelf(.day, now: start.addingTimeInterval(2 * day))
        #expect(place.pictures.isEmpty)
        _ = try await saved(second.save(picture(), now: start.addingTimeInterval(2 * day)))
        let last = try await saved(second.save(picture(), now: start.addingTimeInterval(4 * day)))
        #expect(place.pictures == [second.file(of: last).lastPathComponent])
    }

    @Test func aShorterKeepAppliesAtOnce() async throws {
        let shelf = await shelf(.month), now = start.addingTimeInterval(3 * day)
        _ = try await saved(shelf.save(picture(), now: start))
        let recent = try await saved(shelf.save(picture(), now: now))
        #expect(await shelf.count(losing: .day, now: now) == 1)
        #expect(await shelf.count(losing: .nothing, now: now) == 2)
        await shelf.change(to: .day, now: now)
        #expect(place.pictures == [shelf.file(of: recent).lastPathComponent])
        await shelf.change(to: .nothing, now: now)
        #expect(place.pictures.isEmpty && place.files(place.thumbnails).isEmpty)
    }

    @Test func theOldestGoWhenTheTotalIsTooLarge() async throws {
        let roomy = await shelf()
        var shots: [Shot] = []
        for second in 0..<4 {
            shots.append(try await saved(roomy.save(picture(), now: start.addingTimeInterval(Double(second)))))
        }
        // The four are alike, so half of the total, thumbnails included, has room for two.
        let half = try place.bytesOnDisk() / 2, now = start.addingTimeInterval(9)
        let tight = await shelf(byteLimit: half, now: now)
        #expect(place.pictures.count == 2)
        #expect(await tight.shots(now: now) == [shots[3], shots[2]])
        #expect(try place.bytesOnDisk() <= half)
    }

    @Test func thePictureJustSavedStaysEvenWhenItIsTooLargeOrTheClockWentBack() async throws {
        let shelf = await shelf(byteLimit: 1)
        _ = try await saved(shelf.save(picture(), now: start))
        let last = try await saved(shelf.save(picture(), now: start.addingTimeInterval(-60)))
        #expect(place.pictures == [shelf.file(of: last).lastPathComponent])
    }

    @Test func aFullDiskSavesNothingAndDeletesNothing() async throws {
        let old = try await saved(shelf(.day).save(picture(), now: start))
        let data = try picture(), now = start.addingTimeInterval(day / 2)
        let full = await shelf(.day, now: now, free: 1_000_000_000 + data.count - 1)
        guard case .diskFull = await full.save(data, now: start.addingTimeInterval(2 * day)) else { Issue.record("Not full"); return }
        #expect(place.pictures == [full.file(of: old).lastPathComponent])
        #expect(await shelf(.day, now: now, free: 999_999_999).trouble() == .diskFull)
        let enough = await shelf(.day, now: now, free: 1_000_000_000 + data.count)
        _ = try await saved(enough.save(data, now: now))
    }

    @Test func theRealFreeSpaceCanBeRead() throws {
        #expect(try #require(Shelf.freeSpace(at: place.root)) > 0)
    }

    @Test func aFolderThatCannotBeWrittenIsReported() async throws {
        try Data("in the way".utf8).write(to: place.folder)
        let shelf = await shelf()
        guard case .failed = try await shelf.save(picture(), now: start) else { Issue.record("Not failed"); return }
        #expect(await shelf.shots(now: start).isEmpty)
        #expect(try Data(contentsOf: place.folder) == Data("in the way".utf8))
        guard case .failed = await shelf.trouble() else { Issue.record("No trouble"); return }
        try FileManager.default.removeItem(at: place.folder)
        _ = try await saved(shelf.save(picture(), now: start))
        #expect(await shelf.trouble() == nil)
    }

    @Test func bytesThatAreNotAPNGAreReported() async throws {
        let shelf = await shelf()
        guard case .failed = await shelf.save(Data("not a picture".utf8), now: start) else { Issue.record("Not failed"); return }
        #expect(place.pictures.isEmpty)
    }

    @Test func deletingRemovesThePictureAndItsThumbnail() async throws {
        let shelf = await shelf()
        let gone = try await saved(shelf.save(picture(), now: start))
        let kept = try await saved(shelf.save(picture(), now: start))
        try await shelf.delete([gone])
        try await shelf.delete([gone])
        #expect(await shelf.shots(now: start) == [kept])
        #expect(place.pictures.count == 1 && place.files(place.thumbnails).count == 1)
        #expect(await shelf.thumbnail(of: gone) == nil)
    }

    @Test func aDeleteThatFailsIsReported() async throws {
        let shelf = await shelf()
        let shot = try await saved(shelf.save(picture(), now: start))
        chmod(place.folder.path, 0o500)
        await #expect(throws: (any Error).self) { try await shelf.delete([shot]) }
        #expect(await shelf.shots(now: start) == [shot])
    }

    @Test func leftoversFromACrashGoAndUnknownFilesStay() async throws {
        let first = await shelf()
        let kept = try await saved(first.save(picture(), now: start))
        let lost = try await saved(first.save(picture(), now: start))
        // As if the app stopped after the picture was deleted, and in the middle of two writes.
        try FileManager.default.removeItem(at: first.file(of: lost))
        let half = Shot(taken: start, width: 5, height: 5).name
        try Data("half".utf8).write(to: place.folder.appending(path: half + ".png.partial"))
        try Data("half".utf8).write(to: place.thumbnails.appending(path: half + ".heic.partial"))
        let unknown = ["holiday.png", "notes.partial", "nab-1-2x3-xyz.png"]
        for name in unknown {
            try Data(name.utf8).write(to: place.folder.appending(path: name))
            try Data(name.utf8).write(to: place.thumbnails.appending(path: name))
        }

        let shelf = await shelf()
        #expect(place.pictures == Set(unknown + [shelf.file(of: kept).lastPathComponent]))
        #expect(try place.files(place.thumbnails) == Set(unknown + [place.thumbnail(of: kept).lastPathComponent]))
        #expect(await shelf.shots(now: start) == [kept])
        await shelf.change(to: .nothing, now: start)
        #expect(place.pictures == Set(unknown))
    }

    @Test func aMissingOrUnreadableThumbnailComesBack() async throws {
        let shelf = await shelf()
        let shot = try await saved(shelf.save(picture(900, 600), now: start))
        let file = try place.thumbnail(of: shot), good = try Data(contentsOf: file)
        for damaged in [nil, Data(), Data("junk".utf8)] {
            try FileManager.default.removeItem(at: file)
            try damaged?.write(to: file)
            let image = try #require(await shelf.thumbnail(of: shot))
            #expect(image.width == 480 && image.height == 320)
            #expect(try pixel(100, 100, of: image)[0] > 240)
            #expect(try Data(contentsOf: file) == good)
        }
        try FileManager.default.removeItem(at: place.thumbnails)
        #expect(await shelf.thumbnail(of: shot) != nil)
        #expect(try Data(contentsOf: file) == good)
    }

    @Test(arguments: [
        (960, 480, 480, 240), (480, 960, 240, 480), (3000, 20, 480, 3), (20, 3000, 3, 480),
        (6000, 1, 480, 1), (1, 6000, 1, 480), (1, 1, 1, 1), (17, 9, 17, 9), (480, 480, 480, 480),
    ])
    func thumbnailsFitTheLongSideAndNeverGrow(width: Int, height: Int, smallWidth: Int, smallHeight: Int) async throws {
        let shelf = await shelf()
        let shot = try await saved(shelf.save(picture(width, height), now: start))
        #expect(place.files(place.thumbnails).count == 1)
        let image = try #require(await shelf.thumbnail(of: shot))
        #expect(image.width == smallWidth && image.height == smallHeight)
        // Read as any other app would.
        let source = try #require(CGImageSourceCreateWithURL(place.thumbnail(of: shot) as CFURL, nil))
        #expect(CGImageSourceGetType(source) as String? == UTType.heic.identifier)
        let stored = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(stored.width == smallWidth && stored.height == smallHeight)
    }

    @Test func clearPartsStayClearInTheThumbnail() async throws {
        let shelf = await shelf()
        let shot = try await saved(shelf.save(picture(1000, 500), now: start))
        let image = try #require(await shelf.thumbnail(of: shot))
        #expect(try pixel(360, 120, of: image)[3] < 5)
        #expect(try pixel(120, 120, of: image)[3] > 250)
    }

    @Test func onlyTheUserCanReadAndNothingIsBackedUp() async throws {
        let shelf = await shelf()
        let shot = try await saved(shelf.save(picture(), now: start))
        func mode(_ url: URL) throws -> Int? {
            try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        }
        #expect(try mode(place.folder) == 0o700)
        #expect(try mode(place.thumbnails) == 0o700)
        #expect(try mode(shelf.file(of: shot)) == 0o400)
        func excluded(_ url: URL) throws -> Bool? {
            try URL(filePath: url.path).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup
        }
        #expect(try excluded(place.root) == false)
        #expect(try excluded(place.folder) == true)
    }

    @Test func theDefaultFolderBelongsToOneBundle() {
        let real = Shelf.defaultFolder(bundleIdentifier: "com.mafiefa.nab")
        #expect(real.path.hasSuffix("/Library/Application Support/com.mafiefa.nab/Screenshots"))
        #expect(Shelf.defaultFolder(bundleIdentifier: "com.mafiefa.nab.verify") != real)
        #expect(Shelf.defaultFolder(bundleIdentifier: nil) != real)
    }

    @MainActor @Test func aSavedBlurTellsNothingOfWhatItHides() async throws {
        let shelf = await shelf(), area = CGRect(x: 100, y: 60, width: 300, height: 120)
        var files: [[Data]] = []
        for secret in ["dark", "stripes"] {
            let context = try context(1200, 600)
            context.setFillColor(gray: 0.6, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: 1200, height: 600))
            context.setFillColor(gray: 0, alpha: 1)
            for x in stride(from: 200, to: 800, by: secret == "dark" ? 2 : 7) {
                context.fill(CGRect(x: x, y: 120, width: 2, height: 240))
            }
            let image = try #require(context.makeImage()), rect = CGRect(x: 0, y: 0, width: 600, height: 300)
            let display = FrozenDisplay(frame: rect, visibleFrame: rect, scale: 2, image: image)
            let picture = Picture(image: image, rect: rect, display: display)
            let finished = try #require(Markup.render(picture, marks: [.blur(area)]))
            let shot = try await saved(shelf.save(png(finished), now: start))
            files.append(try [Data(contentsOf: shelf.file(of: shot)), Data(contentsOf: place.thumbnail(of: shot))])
        }
        #expect(files[0] == files[1])
    }
}
