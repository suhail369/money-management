import Foundation
@testable import MoneyCore
import SwiftData
import Testing
@testable import MoneyStorage

/// Pictures next to daily backups, inside one backup file, and back again.
@MainActor @Suite final class PhotoBackupTests {
    let clock = Clock(Day(2026, 12, 23), hour: 9)
    let bank = Account(name: "Main Bank", group: .bank)
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let names = ["test-\(UUID().uuidString)", "test-\(UUID().uuidString)"]
    let store: MoneyStore, backups: Backups
    /// Another iPhone, or this one after the app was deleted.
    let newStore: MoneyStore, newBackups: Backups
    var folder: URL { root.appending(path: "Safe") }
    var photoFolder: URL { folder.appending(path: "MyMoney photos") }
    let today = "2026-12-23 MyMoney.mymoneybackup", tomorrow = "2026-12-24 MyMoney.mymoneybackup"

    init() throws {
        for name in ["Safe", "Old", "New"] { try FileManager.default.createDirectory(at: root.appending(path: name), withIntermediateDirectories: true) }
        store = try MoneyStore(container: MoneyStore.container(at: root.appending(path: "Old/money.store")), now: { [clock] in clock.now })
        newStore = try MoneyStore(container: MoneyStore.container(at: root.appending(path: "New/money.store")), now: { [clock] in clock.now })
        backups = Backups(store: store, folder: root.appending(path: "Old"), defaults: UserDefaults(suiteName: names[0])!)
        newBackups = Backups(store: newStore, folder: root.appending(path: "New"), defaults: UserDefaults(suiteName: names[1])!)
        try store.save(bank, figure: nil)
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
        for name in names { UserDefaults.standard.removePersistentDomain(forName: name) }
    }

    static func picture(_ shade: Double) -> Data { SamplePhoto.file(300, 300, shade: shade) }

    /// Saves an entry with these pictures, and returns their IDs.
    @discardableResult func addEntry(_ shades: Double...) throws -> (entryID: UUID, photoIDs: [UUID]) {
        var draft = EntryDraft(kind: .expense, day: store.today)
        (draft.amount, draft.accountID) = (Money(rupees: 100), bank.id)
        draft.photoIDs = try shades.map { try store.photos.add(Self.picture($0), at: clock.now) }
        try store.save(store.entry(from: draft))
        return (draft.id, draft.photoIDs)
    }

    func nextDay() async {
        clock.now += 86_400
        store.refreshToday()
        await backups.run()
    }

    func files(_ folder: URL) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted() }

    func file(_ id: UUID) -> String { "\(id.uuidString).heic" }

    // MARK: Daily

    @Test func eachPictureIsSavedOnceNextToTheBackups() async throws {
        let first = try addEntry(0.1).photoIDs[0]
        await backups.choose(folder)
        #expect(backups.problem == nil && files(folder) == [today, "MyMoney photos"] && files(photoFolder) == [file(first)])
        #expect(try Data(contentsOf: photoFolder.appending(path: file(first))) == Self.picture(0.1))
        let size = try Data(contentsOf: folder.appending(path: today)).count
        #expect(size < 2_000 && size < Self.picture(0.1).count)

        // Writing it again would send it to iCloud again.
        try Data("same".utf8).write(to: photoFolder.appending(path: file(first)))
        let second = try addEntry(0.9).photoIDs[0]
        await backups.run()
        #expect(files(photoFolder) == [file(first), file(second)].sorted())
        #expect(try Data(contentsOf: photoFolder.appending(path: file(first))) == Data("same".utf8))
    }

    @Test func aPictureGoesWithTheLastBackupThatNeedsIt() async throws {
        let kept = try addEntry(0.1).photoIDs[0], (entryID, photoIDs) = try addEntry(0.9)
        await backups.choose(folder)
        let own = ["notes.txt", "holiday.heic", "\(UUID().uuidString.lowercased()).heic"]
        for name in own { try Data("mine".utf8).write(to: photoFolder.appending(path: name)) }
        try store.delete(entryID: entryID)
        await nextDay()
        #expect(files(folder).count == 3 && files(photoFolder).contains(file(photoIDs[0])))

        // Under another name it is still a backup.
        try FileManager.default.moveItem(at: folder.appending(path: today), to: folder.appending(path: "Before the trip.mymoneybackup"))
        await nextDay()
        #expect(files(photoFolder).contains(file(photoIDs[0])))

        try FileManager.default.removeItem(at: folder.appending(path: "Before the trip.mymoneybackup"))
        await nextDay()
        #expect(files(photoFolder) == (own + [file(kept)]).sorted())
    }

    /// Better a picture too many than one that is missed.
    @Test func nothingGoesWhenABackupCantBeRead() async throws {
        let (entryID, photoIDs) = try addEntry(0.5)
        await backups.choose(folder)
        try store.delete(entryID: entryID)
        try Data([0x1F, 0x8B, 1, 2, 3]).write(to: folder.appending(path: today))
        await nextDay()
        #expect(backups.problem == nil && files(photoFolder) == [file(photoIDs[0])])
    }

    @Test func entriesAreBackedUpEvenWhenPicturesCantBe() async throws {
        try addEntry(0.5)
        // A file where the folder should be.
        try Data().write(to: photoFolder)
        await backups.choose(folder)
        #expect(backups.problem?.hasPrefix("The photos aren't in the backup yet.") == true && backups.lastDate == clock.now)
        await backups.run()
        #expect(files(folder) == [today, "MyMoney photos"])
        try FileManager.default.removeItem(at: photoFolder)
        await backups.run()
        #expect(backups.problem == nil && files(folder) == [today, "MyMoney photos"] && files(photoFolder).count == 1)
    }

    // MARK: One file

    @Test func oneFileHasThePicturesInside() async throws {
        let ids = try addEntry(0.1, 0.9).photoIDs, file = root.appending(path: "One.mymoneybackup")
        try Backups.write(store.backup(), photos: store.photos, to: file)
        let opened = try await newBackups.open(file)
        #expect(opened.backup == store.backup() && opened.photoCount == 2 && opened.missing.isEmpty)
        #expect(await newBackups.bringPhotos(of: opened) == 0)
        try newBackups.restore(opened.backup)
        #expect(newStore.ledger.entries.first?.photoIDs == ids)
        #expect(ids.map { newStore.photos.data($0) } == [Self.picture(0.1), Self.picture(0.9)])
        #expect(try Backups.read(file) == opened.backup)
    }

    @Test func aBackupFileWithoutPicturesStaysAsItWas() throws {
        try addEntry()
        let file = root.appending(path: "One.mymoneybackup")
        try Backups.write(store.backup(), photos: store.photos, to: file)
        #expect(try Data(contentsOf: file) == store.backup().data())
    }

    /// Such as one that a restore couldn't find.
    @Test func aPictureThatIsntOnThePhoneIsLeftOut() async throws {
        let ids = try addEntry(0.1, 0.9).photoIDs, file = root.appending(path: "One.mymoneybackup")
        try store.photos.remove([ids[0]])
        try Backups.write(store.backup(), photos: store.photos, to: file)
        #expect(try await newBackups.open(file).missing == [ids[0]])
        await backups.choose(folder)
        #expect(backups.problem == nil && files(photoFolder) == [self.file(ids[1])])
    }

    @Test func badFilesAreRefused() async throws {
        try addEntry(0.5)
        let file = root.appending(path: "One.mymoneybackup")
        try Backups.write(store.backup(), photos: store.photos, to: file)
        let whole = try Data(contentsOf: file)
        try whole.dropLast(30).write(to: file)
        await #expect(throws: BackupError.damaged) { try await newBackups.open(file) }
        // A spreadsheet is a zip too.
        try Packing.zip([("xl/workbook.xml", Data("x".utf8))]).write(to: file)
        await #expect(throws: BackupError.notABackup) { try await newBackups.open(file) }
        try Packing.zip([("MyMoney.mymoneybackup", Data("x".utf8))]).write(to: file)
        await #expect(throws: BackupError.notABackup) { try await newBackups.open(file) }
    }

    @Test func aDamagedPictureDoesntStopTheRest() async throws {
        let ids = try addEntry(0.1, 0.9).photoIDs, file = root.appending(path: "One.mymoneybackup")
        try Backups.write(store.backup(), photos: store.photos, to: file)
        var data = try Data(contentsOf: file)
        let place = try #require(data.range(of: Self.picture(0.9)))
        data[place.lowerBound + 200] ^= 0xFF
        try data.write(to: file)
        let opened = try await newBackups.open(file)
        #expect(await newBackups.bringPhotos(of: opened) == 1)
        #expect(newStore.photos.data(ids[0]) != nil && newStore.photos.data(ids[1]) == nil)
    }

    // MARK: Restoring a daily one

    @Test(arguments: [false, true]) func onANewPhoneTheFolderIsAskedFor(picksThePhotoFolder: Bool) async throws {
        let ids = try addEntry(0.1, 0.9).photoIDs
        await backups.choose(folder)
        let opened = try await newBackups.open(folder.appending(path: today))
        #expect(opened.missing == Set(ids) && opened.photoCount == 2)
        #expect(await opened.looking(in: root).missing == Set(ids))
        let found = await opened.looking(in: picksThePhotoFolder ? photoFolder : folder)
        #expect(found.missing.isEmpty)
        #expect(await newBackups.bringPhotos(of: found) == 0)
        #expect(ids.map { newStore.photos.data($0) } == [Self.picture(0.1), Self.picture(0.9)])
        // Doing it twice doesn't add them twice.
        #expect(await newBackups.bringPhotos(of: found) == 0)
        #expect(try ModelContext(newStore.photos.container).fetchCount(FetchDescriptor<PhotoRecord>()) == 2)
    }

    @Test func withoutThemEverythingElseComesBack() async throws {
        try addEntry(0.1, 0.9)
        await backups.choose(folder)
        let opened = try await newBackups.open(folder.appending(path: today))
        #expect(await newBackups.bringPhotos(of: opened) == 2)
        try newBackups.restore(opened.backup)
        #expect(newStore.backup().entries == store.backup().entries)
    }

    @Test func thisPhoneAndItsBackupFolderAreLookedInFirst() async throws {
        let ids = try addEntry(0.1, 0.9).photoIDs
        await backups.choose(folder)
        #expect(try await backups.open(folder.appending(path: today)).missing.isEmpty)
        try store.photos.remove([ids[0]])
        let opened = try await backups.open(folder.appending(path: today))
        #expect(opened.missing.isEmpty)
        #expect(await backups.bringPhotos(of: opened) == 0)
        #expect(store.photos.data(ids[0]) == Self.picture(0.1))
        // With daily backup off there is no folder to look in.
        try store.photos.remove([ids[0]])
        backups.turnOff()
        #expect(try await backups.open(folder.appending(path: today)).missing == [ids[0]])
    }

    /// Brought back, a picture must still be there the next time the app opens.
    @Test func whatCameBackStays() async throws {
        let ids = try addEntry(0.1).photoIDs, file = root.appending(path: "One.mymoneybackup")
        try Backups.write(store.backup(), photos: store.photos, to: file)
        clock.now += 60
        let opened = try await newBackups.open(file)
        _ = await newBackups.bringPhotos(of: opened)
        await newBackups.removeUnusedPhotos()
        try newBackups.restore(opened.backup)
        clock.now += 60
        let again = Backups(store: newStore, folder: root.appending(path: "New"), defaults: UserDefaults(suiteName: names[1])!)
        await again.removeUnusedPhotos()
        #expect(newStore.photos.data(ids[0]) != nil)
    }
}
