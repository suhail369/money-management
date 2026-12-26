import Foundation
import Testing
@testable import MoneyCore

/// What the app holds, with changes applied the way the store does it.
private struct App {
    var accounts: [Account] = []
    var categories: [MoneyCategory] = []
    var entries: [LedgerEntry] = []
    var plans: [EMIPlan] = []
    var repeats: [RepeatRule] = []

    var ledger: Ledger { Ledger(accounts: accounts, entries: entries, plans: plans, repeats: repeats) }
    var tree: CategoryTree { CategoryTree(categories) }

    func match(_ file: MoneyManagerFile) -> ImportMatch { ImportMatch(file: file, ledger: ledger, categories: tree) }

    @discardableResult
    mutating func bringIn(_ rows: [OldExport.Row], today: Day = Sample.today, choose: (inout ImportMatch) -> Void = { _ in }) throws -> ImportChanges {
        var match = match(try OldExport.file(rows))
        choose(&match)
        let changes = match.changes(to: ledger, categories: tree, today: today)
        accounts += changes.accounts
        categories += changes.categories
        plans = plans.filter { !changes.removed.contains($0.id) } + changes.plans
        entries = entries.filter { !changes.removed.contains($0.id) } + changes.entries
        post(on: today)
        // Nothing may point to something that isn't there, or have the ID of something else.
        #expect(entries.allSatisfy { ledger.account($0.accountID) != nil && ($0.categoryID == nil || tree[$0.categoryID!] != nil) })
        #expect(Set(entries.map(\.id) + plans.map(\.id)).count == entries.count + plans.count)
        return changes
    }

    /// The app adds instalments by itself when they are due.
    mutating func post(on day: Day) { entries += plans.flatMap { $0.missingEntries(posted: entries, through: day) } }

    func account(_ name: String) -> Account? { accounts.first { $0.name == name } }
    func entry(_ note: String) -> LedgerEntry? { entries.first { $0.note == note } }
    func spent(_ month: Month) -> Money { ledger.spending(in: month).total }
}

@Suite struct ImportMatchTests {
    let today = Sample.today

    @Test(arguments: [
        ("Blue Bank", .bank), ("Salary Account", .bank), ("Cash", .cash), ("Petty cash box", .cash), ("Blue Bank CC", .creditCard), ("Blue Card CC", .creditCard),
        ("Travel Mastercard", .creditCard), ("Green Bank Rupay Card", .creditCard), ("Gold AmEx", .creditCard), ("Blue Debit Card", .debitCard),
        ("Paytm", .prepaid), ("GPay", .prepaid), ("Google Pay", .prepaid), ("PhonePe", .prepaid), ("Amazon Pay", .prepaid), ("Pay Roll Bank", .bank), ("My wallet", .prepaid), ("Mutual fund", .investment), ("Car loan", .loan), ("Accord", .bank), ("Successor Bank", .bank),
    ] as [(String, AccountGroup)])
    func theTypeIsGuessedFromTheName(name: String, group: AccountGroup) {
        #expect(AccountGroup.guess(from: name) == group)
    }

    @Test func anEmptyAppGetsAccountsCategoriesAndEntries() throws {
        var app = App()
        let changes = try app.bringIn([
            OldExport.row("Lunch", on: Day(2026, 12, 20), sub: "Junk Food"),
            OldExport.row("Rice", on: Day(2026, 12, 21)), OldExport.row("Tea", on: Day(2026, 12, 22)),
            OldExport.row("Shoes", account: "Blue Card CC", category: "🛒 Shopping "),
            OldExport.row("Pay", "9000", on: Day(2026, 12, 1), category: "💰 Salary", kind: "Income"),
        ])
        #expect(changes.added == 5 && changes.unchanged == 0 && changes.gone == 0 && changes.removed.isEmpty)
        // The ones used most come first.
        #expect(app.accounts.map(\.name) == ["Main Bank", "Blue Card CC"])
        #expect(app.accounts.map(\.group) == [.bank, .creditCard])
        #expect(app.categories.map(\.name) == ["Food", "Junk Food", "Shopping", "Salary"])
        #expect(app.categories.map(\.emoji) == ["🍜", "", "🛒", "💰"])
        #expect(app.categories.map(\.kind) == [.expense, .expense, .expense, .income])
        #expect(app.categories.map(\.breaksStreak) == [false, true, true, true])
        #expect(app.categories[1].parentID == app.categories[0].id)

        let lunch = try #require(app.entry("Lunch"))
        #expect(lunch.kind == .expense && lunch.day == Day(2026, 12, 20) && lunch.amount == Money(rupees: 250) && lunch.isImported)
        #expect(lunch.categoryID == app.categories[1].id && lunch.accountID == app.accounts[0].id)
        #expect(app.entry("Pay")?.categoryID == app.categories[3].id)
        #expect(app.spent(today.inMonth) == Money(rupees: 1_000))
        #expect(app.ledger.balance(of: app.accounts[0].id, on: today) == nil)
    }

    @Test func theChosenTypeAndOwnerAreUsed() throws {
        var app = App()
        try app.bringIn([OldExport.row(), OldExport.row(account: "Parents")]) { match in
            #expect(match.accounts.map(\.entries) == [1, 1])
            match.accounts[1].place = .new(.savings, .family)
        }
        #expect(app.account("Parents")?.group == .savings && app.account("Parents")?.owner == .family)
        #expect(app.spent(today.inMonth) == Money(rupees: 250))
    }

    @Test func whatTheAppAlreadyHasIsUsed() throws {
        let food = MoneyCategory(name: "food", emoji: "🍔"), junk = MoneyCategory(name: "Junk food", parentID: food.id)
        let incomeFood = MoneyCategory(name: "Food", kind: .income)
        var app = App(accounts: Sample.accounts, categories: [incomeFood, food, junk])
        let changes = try app.bringIn([OldExport.row("A", account: "MAIN BANK", sub: "Junk Food"), OldExport.row("B", sub: "Fruit"), OldExport.row("C", account: "Elsewhere")]) { match in
            #expect(match.accounts.map(\.place) == [.existing(Sample.bank), .existing(Sample.bank), .new(.bank, .mine)])
            match.accounts[2].place = .existing(Sample.savings)
        }
        #expect(changes.accounts.isEmpty)
        #expect(changes.categories.map(\.name) == ["Fruit"] && changes.categories.first?.parentID == food.id)
        #expect(app.entry("A")?.categoryID == junk.id && app.entry("A")?.accountID == Sample.bank)
        #expect(app.entry("C")?.accountID == Sample.savings)
    }

    @Test func aNewAccountNeverTakesANameThatIsThere() throws {
        var app = App(accounts: [Account(name: "Main Bank", group: .bank)])
        try app.bringIn([OldExport.row()]) { $0.accounts[0].place = .new(.bank, .mine) }
        #expect(app.accounts.map(\.name) == ["Main Bank", "Main Bank 2"])
    }

    @Test func whatWasPaidInAnotherCurrencyComesAlong() throws {
        var app = App(), song = OldExport.row("Song", "88.4"), rows = OldExport.emi(count: 6, from: Day(2026, 9, 12))
        (song.original, song.currency) = ("1", "USD")
        (rows[0].original, rows[0].currency) = ("12", "USD")
        try app.bringIn([song] + rows)
        #expect(app.entries.first { $0.note == "Song" }?.original == ForeignAmount(thousandths: 1_000, code: "USD"))
        // Something on EMI has none, so its description says it.
        #expect(app.plans.first?.details == "Original amount: US$12" && app.entries.filter { $0.emi != nil }.allSatisfy { $0.original == nil })
        #expect(try app.bringIn([song] + rows).added == 0)
    }

    // MARK: EMI

    @Test func anEMIIsPutBackTogether() throws {
        var app = App(), rows = OldExport.emi(count: 6, from: Day(2026, 9, 12))
        rows[0].amount = "1000.04"
        rows[1].description = "The big one"
        let changes = try app.bringIn(rows)
        let plan = try #require(app.plans.first)
        #expect(app.plans.count == 1 && changes.added == 6)
        #expect(plan.note == "Fridge" && plan.details == "The big one" && plan.count == 6 && plan.isImported)
        #expect(plan.purchasePrice == Money(paise: 600_004) && plan.instalmentAmount == Money(rupees: 1_000) && plan.interest == .zero)
        #expect(plan.firstDay == Day(2026, 9, 12) && plan.purchaseDay == Day(2026, 9, 12))
        #expect(plan.categoryID == app.categories[0].id && plan.cardID == app.accounts[0].id)
        // What was paid keeps its amount, and the rest comes when it is due.
        #expect(app.entries.map(\.emi?.number) == [1, 2, 3, 4])
        #expect(app.entries.map(\.amount) == [Money(paise: 100_004), Money(rupees: 1_000), Money(rupees: 1_000), Money(rupees: 1_000)])
        #expect(app.entries.allSatisfy { $0.isImported && $0.note == "Fridge" })
        app.post(on: Day(2027, 1, 12))
        #expect(app.entries.last?.day == Day(2027, 1, 12) && app.entries.count == 5)
    }

    @Test func anEMIThatStartsLaterWasBoughtAMonthBefore() throws {
        var app = App()
        try app.bringIn(OldExport.emi(count: 3, from: Day(2027, 1, 8)))
        #expect(app.entries.isEmpty)
        #expect(app.plans.first?.purchaseDay == Day(2026, 12, 8))
        try app.bringIn(OldExport.emi("Sofa", count: 3, from: Day(2027, 3, 8)))
        #expect(app.plans.first { $0.note == "Sofa" }?.purchaseDay == today)
    }

    @Test func monthEndsAreFollowed() throws {
        var app = App()
        let days = [Day(2026, 10, 31), Day(2026, 11, 30), Day(2026, 12, 31)]
        try app.bringIn(days.enumerated().map { OldExport.row("TV (\($0 + 1)/3)", "500", on: $1, account: "Blue Card CC") })
        #expect(app.plans.count == 1)
    }

    @Test func theSameThingBoughtTwiceIsTwoEMIs() throws {
        var app = App()
        try app.bringIn(OldExport.emi(count: 3, from: Day(2025, 1, 5)) + OldExport.emi(count: 3, from: Day(2026, 11, 5)) + OldExport.emi(count: 3, from: Day(2026, 11, 5)))
        #expect(app.plans.count == 3)
        #expect(app.entries.count == 7)
    }

    /// These stay the entries they were, because a plan would change past amounts or days.
    @Test func anUnevenEMIStaysNormalEntries() throws {
        var app = App()
        let full = OldExport.emi(count: 4, from: Day(2026, 11, 12))
        var uneven = OldExport.emi("Uneven", count: 4, from: Day(2026, 11, 12)), moved = OldExport.emi("Moved", count: 4, from: Day(2026, 11, 12))
        uneven[0].amount = "0"
        moved[1].date = OldExport.date(Day(2026, 12, 8))
        let missing = OldExport.emi("Missing", count: 4, from: Day(2026, 11, 12)).dropLast()
        let fromBank = OldExport.emi("Bank", count: 4, from: Day(2026, 11, 12), account: "Main Bank")
        try app.bringIn(full + uneven + moved + missing + fromBank + [OldExport.row("Half (1/2)")])
        #expect(app.plans.map(\.note) == ["Fridge"])
        #expect(app.entries.filter { $0.emi == nil }.count == 4 + 4 + 3 + 4 + 1)
        #expect(app.entry("Uneven (1/4)")?.amount == .zero)
        #expect(app.entry("Moved (4/4)")?.day == Day(2027, 2, 12))
    }

    @Test func everyMonthAddsUpToTheSameAsBefore() throws {
        let rows = OldExport.emi("A", "856.91", count: 12, from: Day(2026, 1, 31)) + OldExport.emi("B", "99.99", count: 3, from: Day(2026, 5, 2), account: "Main Bank")
            + (1...12).map { OldExport.row("Rent \($0)", "\(1_000 + $0).37", on: Day(2026, $0, 3)) }
        var app = App()
        try app.bringIn(rows)
        let file = try OldExport.file(rows)
        for month in 1...12 {
            let old = file.rows.filter { $0.day.inMonth == Month(2026, month) && $0.day <= today }.map(\.amount).sum()
            #expect(app.spent(Month(2026, month)) == old, "\(month)")
        }
    }

    // MARK: Importing again

    static let history = [
        OldExport.row("Lunch", on: Day(2026, 12, 20), sub: "Junk Food"), OldExport.row("Rice", on: Day(2026, 11, 2)),
        OldExport.row("Rent", "9000", on: Day(2026, 10, 1), category: "🏠 Home"),
    ] + OldExport.emi(count: 6, from: Day(2026, 9, 12))

    @Test func theSameFileAgainChangesNothing() throws {
        var app = App()
        try app.bringIn(Self.history)
        let changes = try app.bringIn(Self.history)
        #expect(changes == ImportChanges(unchanged: Self.history.count))
    }

    @Test func onlyWhatIsNewComesIn() throws {
        var app = App()
        try app.bringIn(Self.history)
        app.entries.append(Sample.spend(40, from: app.accounts[0].id))
        let before = app.entries
        // One was changed in Money Manager, one deleted and one added.
        let later = [OldExport.row("Dinner", on: Day(2026, 12, 23)), OldExport.row("Lunch", "300", on: Day(2026, 12, 20), sub: "Junk Food")] + Self.history.dropFirst().filter { $0.note != "Rice" }
        let changes = try app.bringIn(later)
        #expect(changes.added == 2 && changes.gone == 2 && changes.unchanged == 7)
        #expect(changes.accounts.isEmpty && changes.categories.isEmpty && changes.plans.isEmpty)
        #expect(app.entry("Lunch")?.amount == Money(rupees: 300) && app.entry("Rice") == nil)
        #expect(app.entries.contains(before.last!) && app.entries.count == before.count)
    }

    @Test func whatWasChangedInTheAppStays() throws {
        var app = App()
        try app.bringIn(Self.history)
        let bank = try #require(app.accounts.firstIndex { $0.name == "Main Bank" }), food = try #require(app.categories.firstIndex { $0.name == "Food" })
        app.accounts[bank].name = "Salary bank"
        app.categories[food].name = "Eating"
        let lunch = try #require(app.entries.firstIndex { $0.note == "Lunch" })
        (app.entries[lunch].amount, app.entries[lunch].note) = (Money(rupees: 1), "Big lunch")

        let changes = try app.bringIn(Self.history + [OldExport.row("Tea", on: today)])
        #expect(changes.added == 1 && changes.gone == 0 && changes.accounts.isEmpty && changes.categories.isEmpty)
        #expect(app.entry("Big lunch")?.amount == Money(rupees: 1) && app.entry("Lunch") == nil)
        #expect(app.entry("Tea")?.accountID == app.accounts[bank].id && app.entry("Tea")?.categoryID == app.categories[food].id)
    }

    @Test func instalmentsTheAppAddedDontComeTwice() throws {
        var app = App()
        try app.bringIn(Self.history)
        for day in [Day(2027, 1, 20), Day(2027, 5, 1)] {
            app.post(on: day)
            let changes = try app.bringIn(Self.history, today: day)
            #expect(changes == ImportChanges(unchanged: Self.history.count))
        }
        #expect(app.entries.filter { $0.emi != nil }.count == 6)
    }

    @Test func aFileWithOnlyALaterPeriodKeepsTheRest() throws {
        var app = App()
        try app.bringIn(Self.history)
        let before = app
        // Holds instalments 4 to 6, which can't be put together to an EMI by themselves.
        let december = Self.history.filter { Double($0.date)! >= Double(OldExport.date(Day(2026, 12, 1), hour: 0))! }
        let changes = try app.bringIn(december)
        #expect(changes == ImportChanges(unchanged: december.count))
        #expect(app.entries == before.entries && app.plans == before.plans)
    }

    @Test func anEMIGoesWhenMoneyManagerNoLongerHasIt() throws {
        var app = App()
        try app.bringIn(Self.history)
        app.post(on: Day(2027, 1, 12))
        let changes = try app.bringIn(Self.history.filter { !$0.note.hasPrefix("Fridge") } + [OldExport.row("Old", on: Day(2026, 9, 1)), OldExport.row("New", on: Day(2027, 1, 13))], today: Day(2027, 1, 13))
        #expect(app.plans.isEmpty && app.entries.allSatisfy { $0.emi == nil })
        #expect(changes.gone == 6)
    }

    @Test func anEMITurnedIntoANormalPurchaseStaysOne() throws {
        var app = App()
        try app.bringIn(Self.history)
        var purchase = try #require(app.plans.first).purchase
        purchase.emi = nil
        app.plans = []
        app.entries = app.entries.filter { $0.emi == nil } + [purchase]
        let changes = try app.bringIn(Self.history)
        #expect(changes == ImportChanges(unchanged: Self.history.count))
    }

    // MARK: Repeating entries

    @Test func whatTheAppAddedByItselfIsAlreadyHere() throws {
        var app = App()
        let rows = [OldExport.row("Flat rent", "12000", on: Day(2026, 12, 2)), OldExport.row("Lunch", on: Day(2026, 12, 9))]
        try app.bringIn(rows)
        let rule = RepeatRule(repeating: try #require(app.entry("Flat rent")), RepeatTerms(.weekly), today: Day(2026, 12, 2))
        app.repeats = [rule]
        app.entries += rule.entries(through: Day(2026, 12, 16))

        // Money Manager added 9 and 16 Dec too, under another name, and one that only it knows.
        let more = rows + [
            OldExport.row("Rent", "12000", on: Day(2026, 12, 9)), OldExport.row("Flat rent", "12000", on: Day(2026, 12, 16)),
            OldExport.row("Flat rent", "12000", on: Day(2026, 12, 16), hour: 18), OldExport.row("Flat rent", "12500", on: Day(2026, 12, 9)),
            OldExport.row("Flat rent", "12000", on: Day(2026, 12, 9), account: "Cash"), OldExport.row("Back", "12000", on: Day(2026, 12, 9), kind: "Income"),
        ]
        let changes = try app.bringIn(more)
        // One each. The second on 16 Dec, the other amount, account and kind are new.
        #expect(changes.added == 4 && changes.unchanged == 4 && changes.gone == 0)
        #expect(app.entries.filter { $0.repeatID != nil }.count == 2)
        #expect(app.entries.filter { $0.day == Day(2026, 12, 16) }.count == 2)
        // And again without a change.
        #expect(try app.bringIn(more).isEmpty)
    }
}
