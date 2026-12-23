import Foundation
import MoneyCore
import Testing
@testable import MoneyStorage

@MainActor @Suite struct BackupTests {
    let clock = Clock(Day(2026, 12, 23))
    let today = Day(2026, 12, 23)
    let bank = Account(name: "Main Bank", group: .bank)
    let card = Account(name: "Solo Card", group: .creditCard, creditLimit: Money(rupees: 100_000))
    let member = Account(name: "Card A", group: .creditCard)
    let shared = LimitGroup(name: "Shared", limit: Money(rupees: 200_000))
    let food = MoneyCategory(name: "Food", emoji: "🍔", breaksStreak: false)
    let shopping = MoneyCategory(name: "Shopping", emoji: "🛍️")

    func makeStore(url: URL? = nil) throws -> MoneyStore {
        try MoneyStore(container: MoneyStore.container(at: url), now: { [clock] in clock.now })
    }

    func withFolder(_ work: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try work(folder)
    }

    /// Something of every kind the app can store.
    func fill(_ store: MoneyStore) throws {
        try store.save(bank, figure: Money(rupees: 10_000, paise: 5))
        try store.save(card, figure: Money(rupees: 70_000))
        try store.save(member, figure: nil)
        try store.save(shared, cardIDs: [member.id], available: Money(rupees: 150_000))
        try store.save(Account(name: "Parent Bank", group: .bank, owner: .family, isHidden: true), figure: Money(rupees: 900))
        try store.reorder([card.id, bank.id])
        try store.setOffHome(true, accountIDs: [card.id])
        try store.save(food)
        try store.save(shopping)
        try store.save(MoneyCategory(name: "Groceries", parentID: food.id, breaksStreak: false))
        try store.reorder(categoryIDs: [shopping.id, food.id])
        try store.setNoSpend(Set((0..<7).map { today.adding(days: -$0) }), true)
        try store.markRewardsSeen()
        try store.setBudgets([nil: Money(rupees: 80_000), food.id: Money(rupees: 6_000)])
        clock.now += 61.123456
        try store.payCardBill(from: bank.id, to: card.id, amount: Money(rupees: 2_000), day: today, isInFromFigure: false, isInCardFigure: true)
        try store.save(LedgerEntry(kind: .expense, day: today, createdAt: clock.now, amount: Money(rupees: 250, paise: 50), accountID: bank.id,
                                   categoryID: food.id, note: "Lunch, \"special\" 🍛", details: "Line one\nLine two",
                                   emi: EMILink(planID: UUID(), number: 3), isImported: true))
        var phone = EntryDraft(kind: .expense, day: Day(2026, 11, 30))
        (phone.amount, phone.accountID, phone.categoryID, phone.note, phone.details, phone.photoIDs) = (Money(rupees: 60_000), card.id, shopping.id, "Phone", "Blue one", [UUID()])
        phone.emi = EMITerms(count: 12, instalment: Money(rupees: 5_415), firstDay: Day(2026, 12, 5))
        try store.save(store.plan(from: phone))
        var gym = EntryDraft(kind: .expense, day: Day(2026, 12, 9))
        (gym.amount, gym.accountID, gym.categoryID, gym.note, gym.details) = (Money(rupees: 900), bank.id, food.id, "Gym", "Yearly plan")
        try store.save(store.entry(from: gym), repeating: RepeatTerms(.twoWeekly))
        try store.star(EntryTemplate(store.entry(from: gym)))
        var app = EntryDraft(kind: .expense, day: today)
        (app.amount, app.accountID, app.categoryID, app.note, app.original) = (Money(rupees: 1_105), bank.id, food.id, "App", ForeignAmount(thousandths: 12_500, code: "USD"))
        app.photoIDs = [UUID(), UUID()]
        try store.save(store.entry(from: app))
        clock.now += 60
        try store.confirm(.account(bank.id), amount: Money(rupees: 7_000), pending: [])
        try store.confirm(.account(card.id), amount: Money(rupees: 69_000), pending: [ReviewItem.ID(entryID: phone.id, side: .from)])
    }

    /// Everything but the time it was made.
    func content(_ store: MoneyStore) -> Backup {
        var backup = store.backup()
        backup.madeAt = .distantPast
        return backup
    }

    @Test func aRestoredCopyMatchesTheOriginal() throws {
        let store = try makeStore()
        try fill(store)
        let file = try store.backup().data()

        try withFolder { folder in
            let url = folder.appending(path: "money.store")
            try makeStore(url: url).restore(Backup(data: file))
            let copy = try makeStore(url: url)
            #expect(content(copy) == content(store))

            #expect(copy.ledger.accounts == store.ledger.accounts)
            #expect(copy.ledger.groups == store.ledger.groups)
            #expect(Set(copy.ledger.entries) == Set(store.ledger.entries))
            #expect(copy.ledger.entries.count == 5 && copy.ledger.usedCurrencies == ["USD"] && copy.photoIDs.count == 3)
            #expect(copy.ledger.plans == store.ledger.plans)
            #expect(copy.ledger.repeats == store.ledger.repeats && copy.ledger.repeats.first?.next == Day(2027, 1, 6))
            #expect(copy.stars == store.stars && copy.stars.first?.entry.note == "Gym")
            #expect(copy.ledger.plans.first?.choice?.isIncluded == false && copy.ledger.plans.first?.details == "Blue one")
            #expect(copy.ledger.creditLine(.account(card.id), on: today) == store.ledger.creditLine(.account(card.id), on: today))
            #expect(Set(copy.ledger.checkpoints) == Set(store.ledger.checkpoints))
            #expect(copy.categories == store.categories)
            #expect(copy.categories.all.map(\.name) == ["Shopping", "Food", "Groceries"])
            #expect(copy.budgets.amount(food.id, in: today.inMonth) == Money(rupees: 6_000))
            #expect(copy.confirmations(for: .account(bank.id)) == store.confirmations(for: .account(bank.id)))
            #expect(copy.confirmations(for: .account(bank.id)).first?.correction != nil)
            #expect(copy.streak == store.streak)
            #expect(copy.streak.current == 7)
            #expect(copy.newReward == nil)

            #expect(copy.ledger.homeTotals(on: today) == store.ledger.homeTotals(on: today))
            #expect(copy.ledger.homeTotals(on: today).inBank == Money(rupees: 7_000))
            #expect(copy.ledger.spending(in: today.inMonth).total == store.ledger.spending(in: today.inMonth).total)
        }
    }

    @Test func restoringReplacesEverythingThatWasThere() throws {
        let store = try makeStore()
        try fill(store)
        let backup = store.backup()

        try withFolder { folder in
            let url = folder.appending(path: "money.store")
            do {
                let other = try makeStore(url: url)
                let cash = Account(name: "Old Cash", group: .cash)
                try other.save(cash, figure: Money(rupees: 5))
                try other.save(MoneyCategory(name: "Old"))
                try other.setBudgets([nil: Money(rupees: 1)])
                try other.setNoSpend([Day(2026, 11, 1)], true)
                try other.save(LedgerEntry(kind: .expense, day: today, createdAt: clock.now, amount: Money(rupees: 9), accountID: cash.id))
                try other.restore(backup)
                #expect(content(other) == content(store))
            }
            #expect(try content(makeStore(url: url)) == content(store))
        }
    }

    @Test func aStoreCanBeRestoredToItsOwnEarlierState() throws {
        let store = try makeStore()
        try fill(store)
        let before = content(store)
        let backup = store.backup()
        try store.delete(entryID: #require(store.ledger.entries.first).id)
        try store.setHidden(true, accountID: bank.id)
        try store.restore(backup)
        #expect(content(store) == before)
    }

    @Test func countsChangesAndKnowsWhenItIsEmpty() throws {
        let store = try makeStore()
        #expect(store.isEmpty)
        #expect(store.changes == 0)
        try store.save(bank, figure: nil)
        #expect(!store.isEmpty)
        #expect(store.changes == 1)
        #expect(throws: StoreError.nameMissing) { try store.save(Account(name: " ", group: .bank), figure: nil) }
        #expect(store.changes == 1)
    }

    @Test func saysWhatIsInside() throws {
        let store = try makeStore()
        #expect(store.backup().summary == Backup.Summary(accounts: 0, entries: 0, categories: 0, firstDay: nil, lastDay: nil))
        try fill(store)
        try store.save(LedgerEntry(kind: .income, day: Day(2025, 4, 1), createdAt: clock.now, amount: Money(rupees: 1), accountID: bank.id))
        #expect(store.backup().summary == Backup.Summary(accounts: 4, entries: 6, categories: 3, firstDay: Day(2025, 4, 1), lastDay: today))
        #expect(store.backup().madeAt == clock.now)
    }

    // MARK: The file

    /// A file written by the first version. If this fails, people's old backups no longer open.
    nonisolated static let firstVersion = """
        {"format":"MyMoney backup","version":1,"madeAt":819703320.5,
        "accounts":[{"id":"11111111-1111-1111-1111-111111111111","name":"Main Bank","group":"bank","owner":"mine","isHidden":false,"creditLimit":0},
        {"id":"22222222-2222-2222-2222-222222222222","name":"Card A","group":"creditCard","owner":"mine","isHidden":false,"creditLimit":0,"limitGroupID":"33333333-3333-3333-3333-333333333333"}],
        "limitGroups":[{"id":"33333333-3333-3333-3333-333333333333","name":"Shared","limit":20000000}],
        "checkpoints":[{"id":"44444444-4444-4444-4444-444444444444","kind":"account","targetID":"11111111-1111-1111-1111-111111111111","day":20261222,"at":819630000,"amount":1000050,"correction":-500}],
        "entries":[{"id":"55555555-5555-5555-5555-555555555555","kind":"expense","day":20261223,"createdAt":819703000.25,"amount":25050,"fee":0,
        "accountID":"11111111-1111-1111-1111-111111111111","categoryID":"66666666-6666-6666-6666-666666666666","note":"Lunch","details":"",
        "isInFromFigure":false,"isInToFigure":false,"emiNumber":0,"isImported":false}],
        "categories":[{"id":"66666666-6666-6666-6666-666666666666","name":"Food","emoji":"🍔","kind":"expense","breaksStreak":false}],
        "budgets":[{"month":202612,"amount":8000000}],
        "noSpendDays":[20261222],
        "rewards":[{"days":3,"streakStart":20261201}]}
        """

    /// The second version added what was bought on EMI.
    nonisolated static let withPlan = firstVersion.replacingOccurrences(of: #""version":1"#, with: #""version":2"#).replacingOccurrences(of: #""rewards":"#, with: """
        "emiPlans":[{"id":"77777777-7777-7777-7777-777777777777","cardID":"22222222-2222-2222-2222-222222222222","price":6000000,"instalment":541500,"count":12,
        "firstDay":20261205,"purchaseDay":20261130,"createdAt":819630000,"categoryID":"66666666-6666-6666-6666-666666666666","note":"Phone","details":"","isInFigure":false,"isImported":false}],
        "rewards":
        """)

    /// Instalments that came due after the backup was made are added while restoring.
    @Test func aFileWithEMICatchesUp() throws {
        let store = try makeStore()
        clock.now = Day(2027, 1, 10).date()
        store.refreshToday()
        try store.restore(Backup(data: Data(Self.withPlan.utf8)))
        #expect(store.ledger.plans.first?.purchasePrice == Money(rupees: 60_000))
        #expect(store.ledger.entries.compactMap(\.emi?.number).sorted() == [1, 2])
        #expect(store.ledger.spending(in: Month(2027, 1)).total == Money(rupees: 5_415))
    }

    @Test func aFileFromTheFirstVersionStillOpens() throws {
        let store = try makeStore()
        try store.restore(Backup(data: Data(Self.firstVersion.utf8)))
        let bankID = try #require(store.ledger.accounts.first?.id)
        #expect(store.ledger.accounts.map(\.name) == ["Main Bank", "Card A"])
        #expect(store.ledger.accounts.last?.limitGroupID == store.ledger.groups.first?.id)
        #expect(store.ledger.balance(of: bankID, on: today) == Money(rupees: 9_750))
        #expect(store.confirmations(for: .account(bankID)).first?.correction == Money(rupees: -5))
        #expect(store.categories.all.first?.emoji == "🍔")
        #expect(store.budgets.amount(in: today.inMonth) == Money(rupees: 80_000))
        #expect(store.noSpendDays == [Day(2026, 12, 22)])
    }

    @Test(arguments: [
        ("", BackupError.notABackup), ("hello", .notABackup), ("{}", .notABackup), ("[1,2]", .notABackup),
        (#"{"format":"Something else","version":1}"#, .notABackup),
        (#"{"format":"MyMoney backup","version":3,"new":true}"#, .tooNew),
        // An EMI on a card that is missing, and one with more months than the app allows.
        (withPlan.replacingOccurrences(of: #""cardID":"2222"#, with: #""cardID":"9222"#), .damaged),
        (withPlan.replacingOccurrences(of: #""count":12"#, with: #""count":1000000000"#), .damaged),
        (#"{"format":"MyMoney backup","version":1}"#, .damaged),
        (String(firstVersion.dropLast(40)), .notABackup),
        // An amount in another currency without the currency.
        (firstVersion.replacingOccurrences(of: #""emiNumber":0"#, with: #""emiNumber":0,"originalAmount":12500"#), .damaged),
        // An entry whose account is missing.
        (firstVersion.replacingOccurrences(of: #""accountID":"1111"#, with: #""accountID":"9111"#), .damaged),
        (firstVersion.replacingOccurrences(of: "20261223", with: "20261341"), .damaged),
        (firstVersion.replacingOccurrences(of: "202612,", with: "202613,"), .damaged),
        (firstVersion.replacingOccurrences(of: #""kind":"expense","day""#, with: #""kind":"gift","day""#), .damaged),
        // So large that adding it up would crash the app every time it opens.
        (firstVersion.replacingOccurrences(of: "25050", with: "9223372036854775807"), .damaged),
        // Two accounts with the same ID.
        (firstVersion.replacingOccurrences(of: #""id":"22222222-2222-2222-2222-222222222222""#, with: #""id":"11111111-1111-1111-1111-111111111111""#), .damaged),
    ] as [(String, BackupError)])
    func aBadFileIsRefused(text: String, error: BackupError) throws {
        #expect(throws: error) { try Backup(data: Data(text.utf8)) }
    }

    @Test func aDamagedFileIsRefused() throws {
        let store = try makeStore()
        try fill(store)
        var file = try store.backup().data()
        #expect(throws: BackupError.damaged) { try Backup(data: file.prefix(file.count / 2)) }
        file[file.count / 2] ^= 1
        #expect(throws: BackupError.damaged) { try Backup(data: file) }
    }

    /// Better to hear it now than when the backup is needed.
    @Test func aBackupThatCouldNotBeRestoredIsNotWritten() throws {
        var backup = try makeStore().backup()
        backup.entries = [LedgerEntry(kind: .expense, day: today, createdAt: clock.now, amount: Money(rupees: 1), accountID: UUID())]
        #expect(throws: BackupError.damaged) { try backup.data() }
    }

    @Test func tenThousandEntriesAreQuick() throws {
        let store = try makeStore()
        try store.save(bank, figure: Money(rupees: 1))
        try store.save((0..<10_000).map {
            LedgerEntry(kind: .expense, day: today.adding(days: -$0 / 10), createdAt: clock.now, amount: Money(paise: Int64($0 + 1)), accountID: bank.id, note: "Note \($0)")
        })
        let watch = ContinuousClock()
        var file = Data()
        let saving = try watch.measure { file = try store.backup().data() }
        let restoring = try watch.measure { try store.restore(Backup(data: file)) }
        #expect(store.ledger.entries.count == 10_000)
        #expect(file.count < 1_500_000, "\(file.count) bytes")
        #expect(saving < .seconds(3), "\(saving)")
        #expect(restoring < .seconds(8), "\(restoring)")
    }
}

@Suite struct BackupFolderTests {
    func withFolder(_ work: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try work(folder)
    }

    func names(_ folder: URL) throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() }

    @Test func writesOneFileADay() throws {
        try withFolder { url in
            let folder = BackupFolder(url: url)
            let first = try folder.save(Data("one".utf8), on: Day(2026, 12, 3), replacing: nil)
            #expect(first == "2026-12-03 MyMoney.mymoneybackup")
            #expect(try folder.save(Data("two".utf8), on: Day(2026, 12, 3), replacing: first) == first)
            #expect(try String(contentsOf: url.appending(path: first), encoding: .utf8) == "two")
            _ = try folder.save(Data("three".utf8), on: Day(2026, 12, 4), replacing: first)
            #expect(try names(url) == [first, "2026-12-04 MyMoney.mymoneybackup"])
        }
    }

    /// After reinstalling, today's small copy must not take the place of this morning's full one.
    @Test func neverReplacesAFileItDidNotWrite() throws {
        try withFolder { url in
            let folder = BackupFolder(url: url)
            let day = Day(2026, 12, 3)
            let old = try folder.save(Data("everything".utf8), on: day, replacing: nil)
            let new = try folder.save(Data("little".utf8), on: day, replacing: nil)
            #expect(new == "2026-12-03 MyMoney (2).mymoneybackup")
            #expect(try String(contentsOf: url.appending(path: old), encoding: .utf8) == "everything")
            #expect(try folder.save(Data("more".utf8), on: day, replacing: new) == new)
            #expect(try folder.save(Data("other".utf8), on: day, replacing: "2026-12-01 MyMoney.mymoneybackup") == "2026-12-03 MyMoney (3).mymoneybackup")
        }
    }

    @Test func keepsTheNewestAndLeavesOtherFilesAlone() throws {
        try withFolder { url in
            for name in ["MyMoney notes.txt", "2020-01-01 MyMoney copy.mymoneybackup", "Photo.jpg"] { try Data().write(to: url.appending(path: name)) }
            let folder = BackupFolder(url: url)
            var last: String?
            for offset in 0..<33 { last = try folder.save(Data("x".utf8), on: Day(2026, 11, 20).adding(days: offset), replacing: last) }
            let all = try names(url)
            #expect(all.count == 33)
            #expect(all.contains("2020-01-01 MyMoney copy.mymoneybackup") && all.contains("MyMoney notes.txt") && all.contains("Photo.jpg"))
            #expect(!all.contains("2026-11-22 MyMoney.mymoneybackup"))
            #expect(all.contains("2026-11-23 MyMoney.mymoneybackup"))
        }
    }

    @Test func saysWhenTheFolderIsGone() throws {
        let gone = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        #expect(throws: (any Error).self) { try BackupFolder(url: gone).save(Data(), on: Day(2026, 12, 3), replacing: nil) }
    }
}
