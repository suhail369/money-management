import Foundation
import Testing
@testable import MoneyCore

@Suite struct SearchTests {
    static let food = MoneyCategory(name: "Food"), groceries = MoneyCategory(name: "Groceries", parentID: food.id)
    static let snacks = MoneyCategory(name: "Snacks", parentID: food.id)
    static let home = MoneyCategory(name: "Home"), salary = MoneyCategory(name: "Salary", kind: .income)
    static let tree = CategoryTree([food, groceries, snacks, home, salary])

    func entry(_ note: String = "", _ rupees: Int64 = 100, paise: Int64 = 0, _ kind: EntryKind = .expense, _ category: MoneyCategory? = nil,
               details: String = "", day: Day = Sample.today, from account: UUID = Sample.bank, hour: Int = 21) -> LedgerEntry {
        LedgerEntry(kind: kind, day: day, createdAt: Sample.at(hour), amount: Money(rupees: rupees, paise: paise), accountID: account,
                    categoryID: category?.id, note: note, details: details)
    }

    func search(_ entries: [LedgerEntry], plans: [EMIPlan] = [], _ query: EntryQuery) -> EntryResults {
        EntrySearch(ledger: Sample.ledger(entries, plans: plans), categories: Self.tree).results(for: query)
    }

    func notes(_ entries: [LedgerEntry], _ text: String) -> [String] { search(entries, EntryQuery(text: text)).entries.map(\.note) }

    // MARK: Words

    @Test func looksInTheNoteDescriptionCategoriesAndAccounts() {
        let entries = [entry("Pizza night", from: Sample.savings), entry("Party", details: "Two large pizzas\nand juice", from: Sample.savings),
                       entry("Rice", 100, .expense, Self.groceries, from: Sample.savings), entry("Lamp", 100, .expense, Self.home, from: Sample.soloCard)]
        #expect(Set(notes(entries, "pizza")) == ["Pizza night", "Party"])
        #expect(notes(entries, "groc") == ["Rice"])
        #expect(notes(entries, "food") == ["Rice"])
        #expect(notes(entries, "solo") == ["Lamp"])
        #expect(notes(entries, "juice") == ["Party"])
        #expect(notes(entries, "taxi").isEmpty)
    }

    @Test func capitalsAccentsAndPartsOfWordsDoNotMatter() {
        let entries = [entry("Café crème"), entry("किराना"), entry("BUTTERMILK")]
        #expect(notes(entries, "cafe") == ["Café crème"])
        #expect(notes(entries, "CRÈME") == ["Café crème"])
        #expect(notes(entries, "क") == ["किराना"])
        #expect(notes(entries, "किरा") == ["किराना"])
        #expect(notes(entries, "milk") == ["BUTTERMILK"])
    }

    /// The iPhone types the curly one, and notes from elsewhere often have the straight one.
    @Test func bothApostrophesAreTheSame() {
        #expect(notes([entry("Mum's gift")], "mum’s") == ["Mum's gift"])
        #expect(notes([entry("Mum’s gift")], "mum's") == ["Mum’s gift"])
        #expect(NoteIndex(uses: [NoteUse(text: "Mum's gift", day: Sample.today)]).suggestions(for: "mum’s").map(\.text) == ["Mum's gift"])
    }

    @Test func everyWordMustBeThereInAnyOrderAndPlace() {
        let entries = [entry("Pizza", from: Sample.soloCard), entry("Pizza", from: Sample.bank), entry("Taxi", from: Sample.soloCard)]
        #expect(search(entries, EntryQuery(text: "solo pizza")).entries == [entries[0]])
        #expect(search(entries, EntryQuery(text: "  pizza   solo ")).entries == [entries[0]])
        #expect(search(entries, EntryQuery(text: "pizza, solo")).entries == [entries[0]])
        #expect(notes(entries, "pizza taxi").isEmpty)
    }

    @Test func aWordNeverMatchesAcrossTwoPlaces() {
        #expect(notes([entry("Tax", details: "island")], "taxi").isEmpty)
    }

    @Test func aTransferIsFoundByEitherAccount() {
        let transfer = Sample.transfer(500, from: Sample.bank, to: Sample.soloCard)
        #expect(search([transfer], EntryQuery(text: "main")).entries == [transfer])
        #expect(search([transfer], EntryQuery(text: "solo")).entries == [transfer])
        #expect(search([transfer], EntryQuery(accountIDs: [Sample.soloCard])).entries == [transfer])
        #expect(search([transfer], EntryQuery(accountIDs: [Sample.savings])).entries.isEmpty)
    }

    // MARK: Amounts

    @Test(arguments: [("720", ["a", "b"]), ("720.", ["a", "b"]), ("720.5", ["b"]), ("720.50", ["b"]), ("720.00", ["a"]), ("₹720", ["a", "b"]),
                      ("1500", ["c"]), ("1,500", ["c"]), ("₹1,500", ["c"]), ("72", []), ("20", ["d"]), ("0", []), ("15", ["Phone 15"])] as [(String, [String])])
    func aNumberFindsAmountsAndNotes(typed: String, found: [String]) {
        let entries = [entry("a", 720), entry("b", 720, paise: 50), entry("c", 1_500), entry("d", 20), entry("Phone 15", 9)]
        #expect(Set(notes(entries, typed)) == Set(found))
    }

    @Test func aNumberAndAWordWorkTogether() {
        let entries = [entry("Pizza", 720), entry("Taxi", 720), entry("Pizza", 310)]
        #expect(search(entries, EntryQuery(text: "720 pizza")).entries == [entries[0]])
    }

    @Test func numbersTooLongForAnAmountFindNothing() {
        #expect(notes([entry("a", 720)], "99999999999999999999999").isEmpty)
        #expect(notes([entry("a", 720)], "720.505").isEmpty)
        #expect(notes([entry("a", 720)], "7.2.0").isEmpty)
    }

    // MARK: Filters

    @Test func allFiltersMustFit() {
        let entries = [entry("a", 10, .expense, Self.food), entry("bulb", 10, .expense, Self.food, day: Day(2026, 11, 30)),
                       entry("c", 10, .expense, Self.food, from: Sample.soloCard), entry("d", 10, .refund, Self.food), entry("e", 10, .expense, Self.home)]
        let query = EntryQuery(period: .month(Month(2026, 12)), accountIDs: [Sample.bank], categoryIDs: [Self.food.id], kind: .expense)
        #expect(search(entries, query).entries.map(\.note) == ["a"])
        var worded = query
        worded.text = "bulb"
        #expect(search(entries, worded).entries.isEmpty)
    }

    @Test func anyChoiceWithinAFilterIsEnough() {
        let entries = [entry("a", 10, .expense, Self.groceries), entry("b", 10, .expense, Self.home), entry("c", from: Sample.savings), entry("d", from: Sample.soloCard)]
        #expect(Set(search(entries, EntryQuery(categoryIDs: [Self.groceries.id, Self.home.id])).entries.map(\.note)) == ["a", "b"])
        #expect(Set(search(entries, EntryQuery(accountIDs: [Sample.savings, Sample.soloCard])).entries.map(\.note)) == ["c", "d"])
    }

    @Test func aMainCategoryIncludesItsSubcategories() {
        let entries = [entry("a", 10, .expense, Self.food), entry("b", 10, .expense, Self.groceries), entry("c", 10, .expense, Self.home)]
        #expect(Set(search(entries, EntryQuery(categoryIDs: [Self.food.id])).entries.map(\.note)) == ["a", "b"])
        #expect(search(entries, EntryQuery(categoryIDs: [Self.groceries.id])).entries.map(\.note) == ["b"])
    }

    @Test func withoutACategoryLeavesOutTransfers() {
        let gone = LedgerEntry(kind: .expense, day: Sample.today, createdAt: Sample.at(21), amount: Money(rupees: 5), accountID: Sample.bank, categoryID: UUID(), note: "gone")
        let entries = [entry("a"), entry("b", 10, .expense, Self.home), gone, Sample.transfer(50, from: Sample.bank, to: Sample.savings)]
        #expect(Set(search(entries, EntryQuery(includesNoCategory: true)).entries.map(\.note)) == ["a", "gone"])
        #expect(search(entries, EntryQuery(categoryIDs: [Self.home.id], includesNoCategory: true)).entries.count == 3)
    }

    @Test func hiddenAccountsAreSearchedToo() {
        let hidden = Account(name: "Old Wallet", group: .prepaid, isHidden: true)
        let found = LedgerEntry(kind: .expense, day: Sample.today, createdAt: Sample.at(21), amount: Money(rupees: 5), accountID: hidden.id)
        let results = EntrySearch(ledger: Ledger(accounts: [hidden], entries: [found]), categories: Self.tree).results(for: EntryQuery(text: "wallet"))
        #expect(results.entries == [found])
        #expect(results.spent == Money(rupees: 5))
    }

    @Test func nothingToLookForFindsNothing() {
        #expect(EntryQuery().isEmpty)
        #expect(EntryQuery(text: "  ,").isEmpty)
        #expect(search([entry("a")], EntryQuery()).entries.isEmpty)
        #expect(!EntryQuery(kind: .refund).isEmpty)
        #expect(!EntryQuery(text: "a").hasFilters)
        #expect(EntryQuery(includesNoCategory: true).hasFilters)
    }

    @Test func clearingTheFiltersKeepsTheWords() {
        var query = EntryQuery(text: "pizza", period: .year(2026), accountIDs: [Sample.bank], categoryIDs: [Self.food.id], includesNoCategory: true, kind: .income)
        query.clearFilters()
        #expect(query == EntryQuery(text: "pizza"))
    }

    // MARK: Choosing categories

    @Test func choosingAMainCategoryReplacesItsSubcategories() {
        var query = EntryQuery(categoryIDs: [Self.groceries.id, Self.home.id])
        query.toggle(Self.food, in: Self.tree)
        #expect(query.categoryIDs == [Self.food.id, Self.home.id])
        #expect(query.includes(Self.snacks))
        query.toggle(Self.food, in: Self.tree)
        #expect(query.categoryIDs == [Self.home.id])
    }

    @Test func choosingASubcategoryOfAChosenOneNarrowsToIt() {
        var query = EntryQuery(categoryIDs: [Self.food.id])
        query.toggle(Self.groceries, in: Self.tree)
        #expect(query.categoryIDs == [Self.groceries.id])
        #expect(!query.includes(Self.snacks))
        query.toggle(Self.groceries, in: Self.tree)
        #expect(query.categoryIDs.isEmpty)
    }

    // MARK: Order and totals

    @Test func newestComesFirstInMonthsAndDays() {
        let entries = [entry("x1", 100, day: Day(2025, 12, 23)), entry("x2", 200, hour: 9), entry("x3", 300, hour: 11), entry("x4", 50, .income, day: Day(2026, 12, 1)),
                       entry("x5", 80, .refund, day: Day(2026, 11, 30))]
        let months = search(entries, EntryQuery(text: "x")).months
        #expect(months.map(\.month) == [Month(2026, 12), Month(2026, 11), Month(2025, 12)])
        #expect(months[0].days.map(\.day) == [Sample.today, Day(2026, 12, 1)])
        #expect(months[0].days[0].entries.map(\.note) == ["x3", "x2"])
        #expect(months.map(\.spent) == [Money(rupees: 500), Money(rupees: -80), Money(rupees: 100)])
        #expect(months.map(\.received) == [Money(rupees: 50), .zero, .zero])
        #expect(months[0].days[0].spent == Money(rupees: 500))
    }

    @Test func biggestFirstBreaksTiesByDate() {
        let entries = [entry("x1", 100, day: Day(2026, 1, 1)), entry("x2", 900, day: Day(2025, 1, 1)), entry("x3", 100)]
        #expect(search(entries, EntryQuery(text: "x")).biggestFirst.map(\.note) == ["x2", "x3", "x1"])
    }

    @Test func totalsKeepSpendingIncomeAndTransfersApart() {
        let results = search([entry("", 1_000, .expense, Self.food), entry("", 200, .refund, Self.food), entry("", 5_000, .income, Self.salary),
                              Sample.transfer(700, from: Sample.bank, to: Sample.soloCard, fee: 5)], EntryQuery(period: .year(2026)))
        #expect(results.spent == Money(rupees: 805))
        #expect(results.received == Money(rupees: 5_000))
        #expect(results.moved == Money(rupees: 700))
        #expect(!results.leavesOutFamily)
    }

    @Test func familyCountsOnlyWhenItsAccountIsChosen() {
        let entries = [entry("a", 100), entry("b", 40, from: Sample.family)]
        let all = search(entries, EntryQuery(period: .year(2026)))
        #expect(all.entries.count == 2)
        #expect(all.spent == Money(rupees: 100))
        #expect(all.months[0].spent == Money(rupees: 100))
        #expect(all.leavesOutFamily)
        let chosen = search(entries, EntryQuery(accountIDs: [Sample.family]))
        #expect(chosen.spent == Money(rupees: 40))
        #expect(chosen.months[0].days[0].spent == Money(rupees: 40))
        #expect(!chosen.leavesOutFamily)
    }

    @Test func somethingOnEMIIsListedButOnlyItsInstalmentsCount() {
        let plan = EMIPlan(cardID: Sample.soloCard, purchasePrice: Money(rupees: 6_000), instalmentAmount: Money(rupees: 1_000), count: 6,
                           firstDay: Day(2026, 11, 20), purchaseDay: Day(2026, 11, 2), createdAt: Sample.at(9), categoryID: Self.home.id, note: "Fridge")
        let results = search(plan.missingEntries(posted: [], through: Sample.today), plans: [plan], EntryQuery(text: "fridge"))
        #expect(results.entries.count == 3)
        #expect(results.entries.last?.isEMIPurchase == true)
        #expect(results.spent == Money(rupees: 2_000))
    }

    @Test func agreesWithEntriesAndStats() {
        let mixed = StatsTests().mixed, ledger = Sample.ledger(mixed), december = Period.month(Month(2026, 12))
        let search = EntrySearch(ledger: ledger, categories: StatsTests.tree), days = ledger.days(in: Month(2026, 12))
        let month = search.results(for: EntryQuery(period: december))
        #expect(month.spent == days.map(\.spent).sum())
        #expect(month.received == days.map(\.received).sum())
        #expect(month.months.first?.days == days)
        for category in [StatsTests.food, StatsTests.groceries, StatsTests.home, StatsTests.shoes] {
            let results = search.results(for: EntryQuery(period: december, categoryIDs: [category.id]))
            #expect(results.spent == StatsTests().stats(mixed).total(in: december, of: .category(category.id)))
        }
    }

    // MARK: Marking

    @Test func marksEveryWordInANote() {
        let note = "Café, pizza and cafe"
        #expect(EntryQuery(text: "cafe").matches(in: note).map { String(note[$0]) } == ["Café", "cafe"])
        #expect(EntryQuery(text: "piz za").matches(in: note).map { String(note[$0]) } == ["pizza"])
        #expect(EntryQuery(text: "zzz").matches(in: note).isEmpty)
        #expect(EntryQuery().matches(in: note).isEmpty)
    }

    @Test func preparedTextFoldsLikeNoteSuggestions() {
        for text in ["Café CRÈME", "किराना", "ΣΟΦΟΣ", "İstanbul", "Straße 5½", "a\u{301}b", "👩‍👩‍👧 taxi"] {
            #expect(EntrySearch.letters(text) == Array(NoteIndex.key(text).utf8))
        }
    }
}
