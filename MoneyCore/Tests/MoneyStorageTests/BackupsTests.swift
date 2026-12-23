import Foundation
import MoneyCore
import Synchronization
import Testing
@testable import MoneyStorage

@MainActor @Suite final class BackupsTests {
    let clock = Clock(Day(2026, 12, 23))
    let bank = Account(name: "Main Bank", group: .bank)
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let defaultsName = "test-\(UUID().uuidString)"
    let defaults: UserDefaults
    let store: MoneyStore
    var folder: URL { root.appending(path: "Safe") }

    init() throws {
        defaults = try #require(UserDefaults(suiteName: defaultsName))
        store = try MoneyStore(container: MoneyStore.container(at: nil), now: { [clock] in clock.now })
        for name in ["Safe", "App"] { try FileManager.default.createDirectory(at: root.appending(path: name), withIntermediateDirectories: true) }
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
        UserDefaults.standard.removePersistentDomain(forName: defaultsName)
    }

    func makeBackups(_ disk: Disk = Disk()) -> Backups { Backups(store: store, folder: root.appending(path: "App"), defaults: defaults, disk: disk) }

    func names(_ folder: URL) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted() }

    func accounts(in name: String, of folder: URL) throws -> [String] { try Backups.read(folder.appending(path: name)).accounts.map(\.name) }

    @Test func backsUpOnceADayAndAfterChanges() async throws {
        let backups = makeBackups()
        #expect(backups.folderName == nil)
        await backups.run()
        try store.save(bank, figure: Money(rupees: 100))
        await backups.choose(folder)
        #expect(backups.folderName == "Safe")
        #expect(backups.problem == nil)
        #expect(backups.lastDate == clock.now)
        let today = "2026-12-23 MyMoney.mymoneybackup"
        #expect(names(folder) == [today])

        clock.now += 60
        await backups.run()
        #expect(backups.lastDate == clock.now.addingTimeInterval(-60))

        try store.save(Account(name: "Second", group: .bank), figure: nil)
        await backups.run()
        #expect(backups.lastDate == clock.now)
        #expect(names(folder) == [today])
        #expect(try accounts(in: today, of: folder) == ["Main Bank", "Second"])

        clock.now += 86_400
        store.refreshToday()
        await backups.run()
        #expect(names(folder) == [today, "2026-12-24 MyMoney.mymoneybackup"])
    }

    /// After reinstalling, picking the old folder must not put an empty file next to the good ones.
    @Test func anEmptyAppIsNotBackedUp() async throws {
        let backups = makeBackups()
        await backups.choose(folder)
        #expect(backups.folderName == "Safe")
        #expect(backups.problem == nil)
        #expect(names(folder).isEmpty)
        try store.save(bank, figure: nil)
        await backups.run()
        #expect(names(folder).count == 1)
    }

    @Test func remembersTheFolderAfterReopening() async throws {
        try store.save(bank, figure: nil)
        await makeBackups().choose(folder)
        let backups = makeBackups()
        #expect(backups.folderName == "Safe")
        #expect(backups.lastDate == clock.now)
        try store.setHidden(true, accountID: bank.id)
        await backups.run()
        #expect(names(folder).count == 1)
        #expect(try Backups.read(folder.appending(path: names(folder)[0])) == store.backup())
    }

    @Test func followsAFolderThatWasRenamed() async throws {
        try store.save(bank, figure: nil)
        let backups = makeBackups()
        await backups.choose(folder)
        let new = root.appending(path: "Renamed")
        try FileManager.default.moveItem(at: folder, to: new)
        clock.now += 86_400
        store.refreshToday()
        await backups.run()
        #expect(backups.problem == nil)
        #expect(backups.folderName == "Renamed")
        #expect(names(new).count == 2)
    }

    @Test(arguments: [true, false]) func saysWhenTheFolderIsGone(isInTrash: Bool) async throws {
        try store.save(bank, figure: nil)
        let backups = makeBackups()
        await backups.choose(folder)
        if isInTrash {
            try FileManager.default.createDirectory(at: root.appending(path: ".Trash"), withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: folder, to: root.appending(path: ".Trash/Safe"))
        } else {
            try FileManager.default.removeItem(at: folder)
        }
        clock.now += 86_400
        store.refreshToday()
        await backups.run()
        #expect(backups.problem == "The backup folder is gone. Change the folder, or put it back and try again.")
        #expect(backups.lastDate == clock.now.addingTimeInterval(-86_400))
        #expect(makeBackups().problem != nil)

        let other = root.appending(path: "App")
        await backups.choose(other)
        #expect(backups.problem == nil)
        #expect(names(other).count == 1)
    }

    @Test func triesAgainAfterAProblem() async throws {
        try store.save(bank, figure: nil)
        let backups = makeBackups()
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        await backups.choose(folder)
        #expect(backups.problem != nil)
        #expect(backups.lastDate == nil)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        await backups.run()
        #expect(backups.problem == nil)
        #expect(names(folder).count == 1)
    }

    @Test func turningOffStopsIt() async throws {
        try store.save(bank, figure: nil)
        let backups = makeBackups()
        await backups.choose(folder)
        backups.turnOff()
        #expect(backups.folderName == nil)
        #expect(makeBackups().folderName == nil)
        clock.now += 86_400
        store.refreshToday()
        await backups.run()
        #expect(names(folder).count == 1)
    }

    @Test func restoringKeepsWhatWasThere() async throws {
        let backups = makeBackups()
        #expect(backups.safetyCopy == nil)
        let empty = store.backup()
        try store.save(bank, figure: Money(rupees: 100))
        await backups.choose(folder)
        let full = store.backup()

        clock.now += 60
        try backups.restore(empty)
        #expect(store.isEmpty)
        // Today's file has more in it than the app now, so it must stay as it is.
        try store.save(Account(name: "New", group: .cash), figure: nil)
        await backups.run()
        #expect(names(folder).count == 2)
        #expect(try accounts(in: "2026-12-23 MyMoney.mymoneybackup", of: folder) == ["Main Bank"])
        #expect(try accounts(in: "2026-12-23 MyMoney (2).mymoneybackup", of: folder) == ["New"])

        let copy = try Backups.read(#require(backups.safetyCopy))
        #expect(copy.accounts == full.accounts)
        #expect(copy.madeAt == clock.now)
        #expect(makeBackups().safetyCopy != nil)
        try backups.restore(copy)
        #expect(store.ledger.accounts == full.accounts)
        #expect(try Backups.read(#require(backups.safetyCopy)).accounts.map(\.name) == ["New"])
    }

    /// Restoring on a new phone leaves nothing to go back to.
    @Test func nothingIsKeptFromAnEmptyApp() throws {
        let backups = makeBackups()
        var other = store.backup()
        other.accounts = [bank]
        try backups.restore(other)
        #expect(store.ledger.accounts == [bank])
        #expect(backups.safetyCopy == nil)
    }

    // MARK: The file is read back

    /// What the folder of a full iCloud Drive or a broken copy looks like: no error, but only half of the file.
    nonisolated static var halfWritten: Disk {
        let writes = Mutex(0)
        return Disk(write: { data, file in
            let isFirst = writes.withLock { count in count += 1; return count == 1 }
            try data.prefix(isFirst ? data.count / 2 : data.count).write(to: file)
        })
    }

    @Test func aFileThatWasNotWrittenWholeIsNoBackup() async throws {
        try store.save(bank, figure: nil)
        let backups = makeBackups(Self.halfWritten)
        await backups.choose(folder)
        #expect(backups.problem == BackupError.notSaved.errorDescription)
        #expect(backups.lastDate == nil)
        #expect(names(folder).isEmpty)
    }

    @Test func theGoodFileOfTodayStays() async throws {
        try store.save(bank, figure: nil)
        await makeBackups().choose(folder)
        let saved = store.backup()
        clock.now += 60
        try store.save(Account(name: "Second", group: .bank), figure: nil)
        let backups = makeBackups(Self.halfWritten)
        await backups.run()
        #expect(backups.problem == BackupError.notSaved.errorDescription)
        #expect(backups.lastDate == saved.madeAt)
        #expect(names(folder).count == 1)
        #expect(try Backups.read(folder.appending(path: names(folder)[0])) == saved)
        // The next try is a whole one.
        let next = makeBackups()
        await next.run()
        #expect(next.problem == nil)
        #expect(try accounts(in: names(folder)[0], of: folder) == ["Main Bank", "Second"])
    }

    @Test func anOldOneStaysUntilTheNewOneIsSafe() throws {
        let day = Day(2026, 11, 1)
        for number in 0..<BackupFolder.kept { _ = try BackupFolder(url: folder).save(Data("old".utf8), on: day.adding(days: number), replacing: nil) }
        #expect(throws: BackupError.notSaved) { try BackupFolder(url: folder, disk: Self.halfWritten).save(Data("new".utf8), on: Day(2026, 12, 23), replacing: nil) }
        #expect(names(folder).count == BackupFolder.kept && names(folder).first == BackupFolder.fileName(day))
    }

    @Test func aDailyFileBringsEverythingBack() async throws {
        try store.save(bank, figure: Money(rupees: 100))
        try store.save(MoneyCategory(name: "Food"))
        var draft = EntryDraft(kind: .expense, day: store.today)
        (draft.amount, draft.accountID, draft.categoryID, draft.note) = (Money(rupees: 50), bank.id, store.categories.all.first?.id, "Lunch")
        try store.save(store.entry(from: draft), repeating: RepeatTerms(.monthly))
        await makeBackups().choose(folder)

        let empty = try MoneyStore(container: MoneyStore.container(at: nil), now: { [clock] in clock.now })
        let other = try #require(UserDefaults(suiteName: "\(defaultsName)-new"))
        defer { UserDefaults.standard.removePersistentDomain(forName: "\(defaultsName)-new") }
        let newPhone = Backups(store: empty, folder: root.appending(path: "App"), defaults: other)
        try newPhone.restore(await newPhone.open(folder.appending(path: names(folder)[0])).backup)
        #expect(empty.backup() == store.backup())
    }
}
