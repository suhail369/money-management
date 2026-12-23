import Foundation
import MoneyCore
import Testing

@Suite struct RemovingAccountsTests {
    let today = Day(2026, 12, 23)
    let bank = Account(name: "Main Bank", group: .bank), second = Account(name: "Second Bank", group: .savings), cash = Account(name: "Cash", group: .cash)
    let red = Account(name: "Red Card", group: .creditCard, creditLimit: Money(rupees: 50_000)), blue = Account(name: "Blue Card", group: .creditCard, creditLimit: Money(rupees: 80_000))

    func entry(_ rupees: Int64, _ account: Account, _ kind: EntryKind = .expense, to other: Account? = nil, fee: Int64 = 0, day: Day? = nil, note: String = "") -> LedgerEntry {
        LedgerEntry(kind: kind, day: day ?? today, createdAt: (day ?? today).date(), amount: Money(rupees: rupees), fee: Money(rupees: fee), accountID: account.id, toAccountID: other?.id, note: note)
    }

    func ledger(_ entries: [LedgerEntry], checkpoints: [Checkpoint] = [], plans: [EMIPlan] = [], repeats: [RepeatRule] = []) -> Ledger {
        Ledger(accounts: [bank, second, cash, red, blue], entries: entries, checkpoints: checkpoints, plans: plans, repeats: repeats)
    }

    func confirmed(_ account: Account, _ rupees: Int64, on day: Day) -> Checkpoint {
        Checkpoint(target: .account(account.id), day: day, at: day.date(), amount: Money(rupees: rupees))
    }

    func plan(_ card: Account) -> EMIPlan {
        EMIPlan(cardID: card.id, purchasePrice: Money(rupees: 12_000), instalmentAmount: Money(rupees: 1_000), count: 12, firstDay: Day(2026, 11, 5), purchaseDay: Day(2026, 10, 20), createdAt: today.date(), note: "Phone")
    }

    func rule(_ entry: LedgerEntry) -> RepeatRule {
        RepeatRule(id: entry.id, createdAt: entry.createdAt, entry: EntryTemplate(entry), frequency: .monthly, start: entry.day, doneThrough: today)
    }

    // MARK: With its entries

    @Test func itsEntriesGoAndOthersStay() {
        let kept = entry(100, bank), gone = entry(200, red), plan = plan(red), rent = entry(300, cash)
        let before = ledger([kept, gone, rent] + plan.missingEntries(posted: [], through: today), plans: [plan, self.plan(blue)], repeats: [rule(gone), rule(rent)])
        let after = before.removing(red.id, .withEntries)
        #expect(after.accounts == [bank, second, cash, blue])
        #expect(after.entries == [kept, rent])
        #expect(after.plans.map(\.cardID) == [blue.id])
        #expect(after.repeats.map(\.id) == [rent.id])
    }

    /// The other side of a transfer goes too, so a balance can change. Whoever deletes must hear that.
    /// It was paid from somewhere else, so it stays there as an ordinary entry.
    @Test func anInstalmentOnAnotherAccountOutlivesItsEMI() {
        let plan = plan(red), instalments = plan.missingEntries(posted: [], through: today)
        var moved = instalments[0]
        moved.accountID = bank.id
        let after = ledger([moved] + instalments.dropFirst(), plans: [plan]).removing(red.id, .withEntries)
        #expect(after.entries.map(\.id) == [moved.id] && after.entries.map(\.emi) == [nil])
        #expect(after.plans.isEmpty)
    }

    /// Otherwise the app would add it again, on the card.
    @Test func anInstalmentThatGoesWithAnotherAccountStaysGone() {
        let plan = plan(red), instalments = plan.missingEntries(posted: [], through: today)
        var moved = instalments[0]
        moved.accountID = bank.id
        let after = ledger([moved] + instalments.dropFirst(), plans: [plan]).removing(bank.id, .withEntries)
        #expect(after.plans.map(\.skipped) == [[1]])
        #expect(after.plans[0].missingEntries(posted: after.entries, through: today).isEmpty)
    }

    @Test func saysWhichFiguresChange() {
        let start = Day(2026, 12, 1)
        let before = ledger([entry(2_000, bank, .transfer, to: red, day: Day(2026, 12, 10)), entry(500, cash)],
                            checkpoints: [confirmed(bank, 10_000, on: start), confirmed(cash, 900, on: start), confirmed(red, 40_000, on: start)])
        let after = before.removing(red.id, .withEntries)
        #expect(after.checkpoints.map(\.target) == [.account(bank.id), .account(cash.id)])
        #expect(before.figuresChanged(in: after, on: today) == [FigureChange(target: .account(bank.id), before: Money(rupees: 8_000), after: Money(rupees: 10_000))])
    }

    @Test func aTransferTheBankAlreadyCountedChangesNoFigure() {
        let before = ledger([entry(2_000, bank, .transfer, to: red, day: Day(2026, 11, 10))], checkpoints: [confirmed(bank, 10_000, on: Day(2026, 12, 1))])
        #expect(before.figuresChanged(in: before.removing(red.id, .withEntries), on: today).isEmpty)
    }

    // MARK: Moving its entries

    @Test func everythingMovesToTheOtherAccount() {
        let spent = entry(200, red, note: "Shoes"), paid = entry(1_000, bank, .transfer, to: red), plan = plan(red), kept = entry(50, blue)
        let before = ledger([spent, paid, kept] + plan.missingEntries(posted: [], through: today), plans: [plan], repeats: [rule(spent)])
        let after = before.removing(red.id, .movingEntries(to: blue.id))
        #expect(after.accounts == [bank, second, cash, blue])
        #expect(after.entries.map(\.id) == before.entries.map(\.id))
        #expect(after.entries.first == { var moved = spent; moved.accountID = blue.id; return moved }())
        #expect(after.entries[1].accountID == bank.id && after.entries[1].toAccountID == blue.id)
        #expect(after.entries.filter { $0.emi != nil }.allSatisfy { $0.accountID == blue.id })
        #expect(after.plans.map(\.cardID) == [blue.id])
        #expect(after.repeats.map(\.entry.accountID) == [blue.id])
        #expect(after.spending(in: today.inMonth).total == before.spending(in: today.inMonth).total)
    }

    /// Money can't move from an account to itself. Its fee was still spent.
    @Test func aTransferBetweenTheTwoLeavesOnlyItsFee() {
        let free = entry(1_000, second, .transfer, to: bank), costly = entry(2_000, bank, .transfer, to: second, fee: 15, note: "Quick transfer")
        let after = ledger([free, costly], repeats: [rule(free)]).removing(second.id, .movingEntries(to: bank.id))
        #expect(after.entries.map(\.id) == [costly.id])
        let left = after.entries[0]
        #expect(left.kind == .expense && left.amount == Money(rupees: 15) && left.fee == .zero && left.accountID == bank.id && left.toAccountID == nil && left.note == "Quick transfer")
        #expect(after.repeats.isEmpty)
    }

    /// The same as changing the account on each entry by hand.
    @Test func entriesAfterTheOtherFigureCountInIt() {
        let before = ledger([entry(300, second, day: Day(2026, 11, 20)), entry(700, second, day: Day(2026, 12, 20))], checkpoints: [confirmed(bank, 10_000, on: Day(2026, 12, 1))])
        let after = before.removing(second.id, .movingEntries(to: bank.id))
        #expect(before.figuresChanged(in: after, on: today) == [FigureChange(target: .account(bank.id), before: Money(rupees: 10_000), after: Money(rupees: 9_300))])
    }

    @Test func cardsMoveToCardsAndOthersToOthers() {
        let hidden = Account(name: "Old Card", group: .creditCard, isHidden: true)
        let ledger = Ledger(accounts: [bank, second, red, blue, hidden, cash])
        #expect(ledger.placesToMove(from: red.id) == [blue])
        #expect(ledger.placesToMove(from: bank.id) == [second, cash])
        #expect(Ledger(accounts: [bank, red]).placesToMove(from: red.id).isEmpty)
    }

    @Test func saysWhatIsOnIt() {
        let plan = plan(red), first = entry(200, red, day: Day(2025, 3, 4)), last = entry(10, bank, .transfer, to: red, day: Day(2026, 12, 9))
        let ledger = ledger([last, entry(5, bank), first] + plan.missingEntries(posted: [], through: today), plans: [plan], repeats: [rule(first)])
        #expect(ledger.contents(of: red.id) == AccountContents(entries: 2, plans: 1, repeats: 1, days: Day(2025, 3, 4)...Day(2026, 12, 9)))
        #expect(ledger.contents(of: second.id) == AccountContents(entries: 0, plans: 0, repeats: 0, days: nil))
    }
}
