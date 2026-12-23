import Foundation
import Testing
@testable import MoneyCore

@Suite struct QuickAddTests {
    let today = Sample.today
    let home = MoneyCategory(id: Sample.rent, name: "Home"), food = MoneyCategory(id: Sample.food, name: "Food")
    let fruit = MoneyCategory(name: "Fruit", parentID: Sample.food)
    var categories: CategoryTree { CategoryTree([home, food, fruit]) }

    func spend(_ note: String, _ ago: Int, _ rupees: Int64 = 40, from account: UUID = Sample.bank, category: UUID? = Sample.food) -> LedgerEntry {
        var entry = Sample.spend(rupees, from: account, day: today.adding(days: -ago), category: category)
        entry.note = note
        return entry
    }

    func quick(_ entries: [LedgerEntry], stars: [Star] = [], repeats: [RepeatRule] = [], plans: [EMIPlan] = [], hidden: Set<UUID> = []) -> QuickAdd {
        QuickAdd(ledger: ledger(entries, repeats: repeats, plans: plans, hidden: hidden), categories: categories, stars: stars, today: today)
    }

    func ledger(_ entries: [LedgerEntry] = [], repeats: [RepeatRule] = [], plans: [EMIPlan] = [], hidden: Set<UUID> = []) -> Ledger {
        var accounts = Sample.accounts
        for index in accounts.indices where hidden.contains(accounts[index].id) { accounts[index].isHidden = true }
        return Ledger(accounts: accounts, groups: Sample.groups, entries: entries, plans: plans, repeats: repeats)
    }

    func star(_ entry: LedgerEntry) -> Star { Star(addedAt: Sample.at(9), entry: EntryTemplate(entry)) }

    func often(_ quick: QuickAdd) -> [String] { quick.results(for: "").entries.map(\.note) }
    func found(_ quick: QuickAdd, _ text: String) -> [String] { quick.results(for: text).entries.map(\.note) }

    // MARK: Often used

    @Test func needsTwiceInNinetyDays() {
        let entries = [spend("Bus", 1), spend("Bus", 5), spend("Tea", 2), spend("Milk", 3), spend("Milk", 90), spend("Eggs", 3), spend("Eggs", 89)]
        #expect(often(quick(entries)) == ["Bus", "Eggs"])
    }

    @Test func leavesTheAmountAndDescriptionEmpty() throws {
        var first = spend("Bus", 1, 40), second = spend("Bus", 2, 55)
        (first.details, second.details) = ("To work", "To work")
        let bus = try #require(quick([first, second]).results(for: "").entries.first)
        #expect(bus == EntryTemplate(kind: .expense, amount: .zero, accountID: Sample.bank, categoryID: Sample.food, note: "Bus"))
    }

    @Test func sameMeansKindNoteCategoryAndAccounts() {
        let base = spend("Bus", 1)
        var income = spend("Bus", 2)
        income.kind = .income
        #expect(often(quick([base, income])).isEmpty)
        #expect(often(quick([base, spend("Bus", 2, category: Sample.rent)])).isEmpty)
        #expect(often(quick([base, spend("Bus", 2, from: Sample.savings)])).isEmpty)
        #expect(often(quick([base, spend("Tea", 2)])).isEmpty)
        // Capitals, spaces and accents don't make another one. The newest spelling is shown.
        #expect(often(quick([spend(" BUS ", 9), spend("bús", 5), base])) == ["Bus"])
    }

    @Test func recentUseCountsMore() {
        // Six times two months ago, against three times this week.
        let old = (0..<6).map { spend("Gym", 60 + $0) }, new = (0..<3).map { spend("Bus", $0) }
        #expect(often(quick(old + new)) == ["Bus", "Gym"])
        // A future one isn't worth more than one of today.
        #expect(often(quick([spend("Trip", -20), spend("Trip", -21), spend("Bus", 0), spend("Bus", 0), spend("Bus", 1)])) == ["Bus", "Trip"])
    }

    @Test func showsEightAtMost() {
        let entries = (1...12).flatMap { n in [spend("Note \(n)", n), spend("Note \(n)", n)] }
        #expect(often(quick(entries)) == (1...8).map { "Note \($0)" })
    }

    @Test func leavesOutWhatAddsItself() {
        var instalment = spend("Phone", 1), added = spend("Rent", 1)
        (instalment.emi, added.repeatID) = (EMILink(planID: UUID(), number: 2), UUID())
        #expect(often(quick([instalment, instalment, added, added])).isEmpty)
        // Also ones the user added, while a repeat adds the same.
        let rent = [spend("Rent", 1), spend("Rent", 30)]
        let rule = RepeatRule(repeating: spend("rent", 40, 9_000), RepeatTerms(), today: today)
        #expect(often(quick(rent, repeats: [rule])).isEmpty && found(quick(rent, repeats: [rule]), "rent").isEmpty)
        #expect(often(quick(rent)) == ["Rent"])
    }

    @Test func leavesOutHiddenAccounts() {
        let moved = [1, 2].map { ago in
            var entry = Sample.transfer(500, from: Sample.bank, to: Sample.savings, day: today.adding(days: -ago))
            entry.note = "Saving"
            return entry
        }
        let entries = moved + [spend("Bus", 1), spend("Bus", 2)]
        #expect(Set(often(quick(entries))) == ["Saving", "Bus"])
        #expect(often(quick(entries, hidden: [Sample.savings])) == ["Bus"])
        #expect(often(quick(entries, hidden: [Sample.bank])).isEmpty)
        let stars = [star(moved[0]), star(entries[2])]
        #expect(quick([], stars: stars, hidden: [Sample.savings]).results(for: "").stars == [stars[1]])
    }

    @Test func needsSomethingToRecogniseItBy() {
        let bare = [spend("", 1, category: nil), spend(" ", 2, category: nil)], named = [spend("", 1), spend("", 2)]
        let moved = [1, 2].map { Sample.transfer(500, from: Sample.bank, to: Sample.savings, day: today.adding(days: -$0)) }
        #expect(quick(bare).results(for: "").entries.isEmpty)
        #expect(quick(named).results(for: "").entries.map(\.categoryID) == [Sample.food])
        #expect(quick(moved).results(for: "").entries.map(\.kind) == [.transfer])
    }

    // MARK: Starred

    @Test func starredOnesAreNotListedTwice() {
        let stars = [star(spend("Tea", 400, 15)), star(spend("bus", 300, 35))]
        let all = quick([spend("Bus", 1), spend("Bus", 2), spend("Milk", 1), spend("Milk", 3)], stars: stars).results(for: "")
        #expect(all.stars == stars && all.entries.map(\.note) == ["Milk"])
    }

    // MARK: Finding

    @Test func findsWhatWasAddedOnce() {
        let entries = [spend("Shoe repair", 80), spend("Shoes", 91), spend("Mango", 3, category: fruit.id), spend("Bus", 1, from: Sample.soloCard)]
        let all = quick(entries)
        #expect(found(all, "shoe") == ["Shoe repair"])
        // By category, the one it is in, and account.
        #expect(found(all, "fruit") == ["Mango"] && found(all, "food") == ["Bus", "Mango", "Shoe repair"])
        #expect(found(all, "SOLO bus") == ["Bus"] && found(all, "bus tea").isEmpty)
        // Spaces alone are nothing to look for.
        #expect(found(all, "  ").isEmpty)
        // Their amount is left empty, so it isn't zero either.
        #expect(found(all, "0").isEmpty)
    }

    @Test func findsStarsByTheirAmountToo() {
        let stars = [star(spend("Tea", 1, 15)), star(spend("Bus", 1, 150))]
        #expect(quick([], stars: stars).results(for: "tea").stars == [stars[0]])
        #expect(quick([], stars: stars).results(for: "150").stars == [stars[1]])
        #expect(quick([], stars: stars).results(for: "milk").stars.isEmpty)
    }

    @Test func stopsAtThirty() {
        #expect(quick((1...50).map { spend("Shop \($0)", $0) }).results(for: "shop").entries.count == 30)
    }

    // MARK: Filling the add screen

    @Test func aDraftHasEverythingButTheDay() {
        var entry = Sample.transfer(500, from: Sample.bank, to: Sample.savings, fee: 5, day: Day(2026, 11, 3))
        (entry.note, entry.details) = ("Saving", "For the trip")
        let draft = ledger().draft(EntryTemplate(entry), on: today, categories: categories)
        #expect(draft.id != entry.id && draft.day == today && draft.kind == .transfer && draft.repeats == nil && draft.emi == nil)
        #expect(draft.amount == Money(rupees: 500) && draft.fee == Money(rupees: 5) && draft.note == "Saving" && draft.details == "For the trip")
        #expect(draft.accountID == Sample.bank && draft.toAccountID == Sample.savings)
    }

    @Test func aDraftLeavesOutWhatIsHiddenOrGone() {
        let entry = EntryTemplate(spend("Bus", 1, category: UUID()))
        let draft = ledger(hidden: [Sample.bank]).draft(entry, on: today, categories: categories)
        #expect(draft.accountID == nil && draft.categoryID == nil && draft.note == "Bus")
        let moved = EntryTemplate(Sample.transfer(500, from: Sample.bank, to: UUID()))
        #expect(ledger().draft(moved, on: today, categories: categories).toAccountID == nil)
    }
}
