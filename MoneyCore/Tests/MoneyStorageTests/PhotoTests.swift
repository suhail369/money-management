import CoreGraphics
import Foundation
import ImageIO
import MoneyCore
import Testing
import UniformTypeIdentifiers
@testable import MoneyStorage

/// Invented pictures.
enum SamplePhoto {
    /// A picture with stripes, a place and a camera in its hidden details. `turned` is how a phone held upright saves it.
    static func file(_ width: Int, _ height: Int, turned: Bool = false, type: UTType = .jpeg, shade: Double = 0.5) -> Data {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(red: shade, green: 0.2, blue: 0.8, alpha: 1)
        for x in stride(from: 0, to: width, by: 20) { context.fill(CGRect(x: x, y: 0, width: 10, height: height / 2)) }
        let data = NSMutableData(), file = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(file, context.makeImage()!, [
            kCGImagePropertyOrientation: turned ? 6 : 1,
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 12.5, kCGImagePropertyGPSLatitudeRef: "N"],
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFMake: "Camera"],
        ] as CFDictionary)
        CGImageDestinationFinalize(file)
        return data as Data
    }

    /// As a camera saves it: grain all over, so there is a lot to store.
    static func fromCamera() -> Data {
        let (width, height) = (3_024, 4_032)
        var seed: UInt32 = 7
        let grain = (0..<width * height).map { index -> UInt8 in
            seed = seed &* 1_664_525 &+ 1_013_904_223
            return UInt8((index / width / 8) % 160 + 40) + UInt8(seed >> 28)
        }
        let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: [],
                            provider: CGDataProvider(data: Data(grain) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        let data = NSMutableData(), file = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(file, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        CGImageDestinationFinalize(file)
        return data as Data
    }

    static func type(_ data: Data) -> UTType? { CGImageSourceCreateWithData(data as CFData, nil).flatMap(CGImageSourceGetType).flatMap { UTType($0 as String) } }

    static func properties(_ data: Data) -> [CFString: Any] {
        CGImageSourceCreateWithData(data as CFData, nil).flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [CFString: Any] } ?? [:]
    }

    static func size(_ data: Data) -> [Int] { [properties(data)[kCGImagePropertyPixelWidth] as? Int ?? 0, properties(data)[kCGImagePropertyPixelHeight] as? Int ?? 0] }
}

@Suite struct PhotoPreparingTests {
    @Test func aLargePictureIsMadeSmallerAndLosesItsHiddenDetails() throws {
        let file = SamplePhoto.file(4_000, 3_000, turned: true)
        #expect(SamplePhoto.properties(file)[kCGImagePropertyGPSDictionary] != nil)
        let photo = try Photo.prepared(file), properties = SamplePhoto.properties(photo)
        // Turned the right way up, because the note that says so is gone too.
        #expect(SamplePhoto.size(photo) == [1_500, 2_000])
        #expect(properties[kCGImagePropertyGPSDictionary] == nil && properties[kCGImagePropertyOrientation] as? Int ?? 1 == 1)
        #expect((properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any])?[kCGImagePropertyTIFFMake] == nil)
        #expect(SamplePhoto.type(photo) == .heic)
    }

    @Test func aCameraPhotoTakesLittleSpace() throws {
        let file = SamplePhoto.fromCamera(), photo = try Photo.prepared(file)
        #expect(file.count > 3_000_000)
        #expect(photo.count < 250_000)
        #expect(SamplePhoto.size(photo) == [1_500, 2_000])
    }

    @Test func aSharedPhotoOpensAnywhere() throws {
        let photo = try Photo.prepared(SamplePhoto.file(300, 200)), shared = try #require(Photo.forSharing(photo))
        #expect(SamplePhoto.type(shared) == .jpeg && SamplePhoto.size(shared) == [300, 200])
        #expect(Photo.forSharing(Data("not a picture".utf8)) == nil)
    }

    @Test func aSmallOneKeepsItsSize() throws { #expect(SamplePhoto.size(try Photo.prepared(SamplePhoto.file(300, 200, type: .png))) == [300, 200]) }

    @Test func seeThroughPartsBecomeWhite() throws {
        let image = try #require(Photo.image(try Photo.prepared(SamplePhoto.file(40, 40, type: .png)), upTo: 40))
        var pixel = [UInt8](repeating: 0, count: 4)
        CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            .draw(image, in: CGRect(x: 0, y: -35, width: 40, height: 40))
        #expect(pixel[0] > 240 && pixel[1] > 240 && pixel[2] > 240)
    }

    @Test(arguments: [Data(), Data("not a picture".utf8), SamplePhoto.file(300, 200).prefix(40)]) func anythingElseIsRefused(data: Data) {
        #expect(throws: PhotoError.unreadable) { try Photo.prepared(data) }
    }
}

@MainActor @Suite final class PhotoStoreTests {
    let clock = Clock(Day(2026, 12, 23), hour: 9)
    let today = Day(2026, 12, 23)
    let bank = Account(name: "Main Bank", group: .bank), card = Account(name: "Solo Card", group: .creditCard, creditLimit: Money(rupees: 100_000))
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let defaultsName = "test-\(UUID().uuidString)"

    init() throws { try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true) }

    deinit {
        try? FileManager.default.removeItem(at: root)
        UserDefaults.standard.removePersistentDomain(forName: defaultsName)
    }

    /// The same data each time, as when the app opens again.
    func open() throws -> (MoneyStore, Backups) {
        clock.now += 60
        let store = try MoneyStore(container: MoneyStore.container(at: root.appending(path: "money.store")), now: { [clock] in clock.now })
        return (store, Backups(store: store, folder: root, defaults: UserDefaults(suiteName: defaultsName)!))
    }

    func addPhoto(_ store: MoneyStore, _ shade: Double = 0.5) throws -> UUID {
        clock.now += 1
        // Big enough to get a file of its own.
        return try store.photos.add(SamplePhoto.file(700, 700, type: .bmp, shade: shade), at: clock.now)
    }

    func draft(_ photoIDs: [UUID], from account: Account? = nil, _ rupees: Int64 = 100) -> EntryDraft {
        var draft = EntryDraft(kind: .expense, day: today)
        (draft.amount, draft.accountID, draft.photoIDs) = (Money(rupees: rupees), (account ?? bank).id, photoIDs)
        return draft
    }

    /// The files next to the database.
    func fileCount() -> Int {
        (FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []).filter { $0.path.contains("_EXTERNAL_DATA/") }.count
    }

    @Test func aPhotoIsThereAfterOpeningTheAppAgain() throws {
        let (store, _) = try open()
        try store.save(bank, figure: nil)
        let ids = [try addPhoto(store, 0.1), try addPhoto(store, 0.9)]
        try store.save(store.entry(from: draft(ids)))
        let (again, _) = try open(), entry = try #require(again.ledger.entries.first)
        #expect(entry.photoIDs == ids && again.ledger.draft(editing: entry).photoIDs == ids)
        #expect(again.photos.data(ids[0]) == SamplePhoto.file(700, 700, type: .bmp, shade: 0.1) && again.photos.data(ids[1]) != again.photos.data(ids[0]))
        #expect(again.photos.data(UUID()) == nil)
        // Copies and stars leave it out.
        #expect(again.ledger.draft(EntryTemplate(entry), on: today, categories: again.categories).photoIDs.isEmpty)
        #expect(fileCount() == 2)
    }

    @Test func onlyWhatNothingNeedsGoesWhenTheAppOpens() async throws {
        let (store, _) = try open()
        try store.save(bank, figure: nil)
        let kept = try addPhoto(store), deleted = try addPhoto(store), cancelled = try addPhoto(store)
        try store.save(store.entry(from: draft([kept])))
        try store.save(store.entry(from: draft([deleted])))

        let (second, secondBackups) = try open()
        await secondBackups.removeUnusedPhotos()
        #expect(second.photos.data(cancelled) == nil && second.photos.data(deleted) != nil && second.photos.data(kept) != nil)
        let entry = try #require(second.ledger.entries.first { $0.photoIDs == [deleted] }), undo = second.undo(of: entry.id)
        try second.delete(entryID: entry.id)
        // It was needed when the app opened, so it can still be brought back.
        await secondBackups.removeUnusedPhotos()
        #expect(second.photos.data(deleted) != nil)
        try second.send(undo)
        #expect(second.ledger.entries.contains { $0.photoIDs == [deleted] })
        try second.delete(entryID: entry.id)
        // One that a form just added isn't on an entry yet.
        let new = try addPhoto(second)
        await secondBackups.removeUnusedPhotos()
        #expect(second.photos.data(new) != nil)

        let (third, thirdBackups) = try open()
        await thirdBackups.removeUnusedPhotos()
        #expect(third.photos.data(deleted) == nil && third.photos.data(new) == nil && third.photos.data(kept) != nil)
        #expect(fileCount() == 1)
    }

    @Test func theCopyFromBeforeARestoreKeepsItsPhotos() async throws {
        let (store, backups) = try open()
        let empty = store.backup()
        try store.save(bank, figure: nil)
        let id = try addPhoto(store)
        try store.save(store.entry(from: draft([id])))
        try backups.restore(empty)
        #expect(store.isEmpty)

        let (second, secondBackups) = try open()
        await secondBackups.removeUnusedPhotos()
        #expect(second.photos.data(id) != nil)
        try secondBackups.restore(Backups.read(#require(secondBackups.safetyCopy)))
        #expect(second.ledger.entries.first?.photoIDs == [id])
    }

    /// Better a picture too many than one that is missed.
    @Test func nothingGoesWhenThatCopyCantBeRead() async throws {
        let (store, _) = try open()
        let id = try addPhoto(store)
        try Data("broken".utf8).write(to: root.appending(path: "Before restore.mymoneybackup"))
        let (second, backups) = try open()
        await backups.removeUnusedPhotos()
        #expect(second.photos.data(id) != nil)
    }

    @Test func turningAPurchaseIntoEMIAndBackKeepsThem() async throws {
        let (store, _) = try open()
        try store.save(card, figure: Money(rupees: 90_000))
        let id = try addPhoto(store)
        var draft = draft([id], from: card, 6_000)
        try store.save(store.entry(from: draft))
        draft.emi = EMITerms(count: 3, firstDay: today)
        try store.save(store.plan(from: draft))
        let (second, backups) = try open(), plan = try #require(second.ledger.plans.first)
        await backups.removeUnusedPhotos()
        #expect(plan.photoIDs == [id] && plan.purchase.photoIDs == [id] && second.photos.data(id) != nil)
        #expect(second.ledger.entries.allSatisfy { $0.photoIDs.isEmpty })
        var back = second.ledger.draft(editing: plan.purchase)
        #expect(back.photoIDs == [id])
        back.emi = nil
        try second.save(second.entry(from: back))
        #expect(second.ledger.entries.map(\.photoIDs) == [[id]])
    }

    @Test func oneCanBeTakenOffAnEntryOrAnEMI() throws {
        let (store, _) = try open()
        try store.save(bank, figure: nil)
        try store.save(card, figure: Money(rupees: 90_000))
        let a = try addPhoto(store), b = try addPhoto(store)
        var emi = draft([a, b], from: card, 6_000)
        emi.emi = EMITerms(count: 3, firstDay: today)
        let entry = draft([a, b])
        try store.save(store.entry(from: entry))
        try store.save(store.plan(from: emi))
        for id in [entry.id, emi.id] {
            let undo = store.undo(of: id)
            #expect(try store.removePhoto(a, from: id)?.photoIDs == [b])
            #expect(store.ledger.activity.first { $0.id == id }?.photoIDs == [b])
            try store.send(undo)
            #expect(store.ledger.activity.first { $0.id == id }?.photoIDs == [a, b])
        }
        #expect(try store.removePhoto(a, from: UUID()) == nil)
    }

    @Test func atMostThreeAreKept() throws {
        let (store, _) = try open()
        try store.save(bank, figure: nil)
        let ids = (0..<5).map { _ in UUID() }
        #expect(try store.entry(from: draft(ids)).photoIDs == Array(ids.prefix(LedgerEntry.mostPhotos)))
    }
}
