import Foundation
import Testing
@testable import MoneyCore

@Suite struct EntryTests {
    let today = Sample.today

    // MARK: Starting an entry

    @Test func startsOnTheAccountUsedLastForThatKind() {
        var salary = Sample.spend(9, from: Sample.savings, created: Sample.at(22))
        salary.kind = .income
        let ledger = Sample.ledger([Sample.spend(1, from: Sample.soloCard, created: Sample.at(21)), Sample.spend(1, created: Sample.at(20)), salary])
        #expect(ledger.draft(.expense, on: today).accountID == Sample.soloCard)
        #expect(ledger.draft(.income, on: today).accountID == Sample.savings)
        #expect(ledger.draft(.transfer, on: today).accountID == Sample.bank)
        #expect(ledger.draft(.transfer, on: today).toAccountID == nil)
    }

    @Test func neverStartsOnAHiddenAccount() {
        let hidden = Account(name: "Old", group: .bank, isHidden: true)
        let loan = Account(name: "Loan", group: .loan), cash = Account(name: "Cash", group: .cash)
        let used = Sample.spend(1, from: hidden.id)
        #expect(Ledger(accounts: [hidden, loan, cash], entries: [used]).draft(.expense, on: today).accountID == cash.id)
        #expect(Ledger(accounts: [hidden, loan]).draft(.expense, on: today).accountID == loan.id)
        #expect(Ledger(accounts: [hidden]).draft(.expense, on: today).accountID == nil)
    }

    @Test func editingStartsFromWhatWasSaved() {
        var entry = Sample.transfer(500, from: Sample.bank, to: Sample.savings, fee: 5, created: Sample.at(19))
        (entry.note, entry.details) = ("Rent share", "For December")
        let ledger = Sample.ledger([entry], [Sample.confirmed(.account(Sample.bank), rupees: 100), Sample.confirmed(.account(Sample.savings), rupees: 100, hour: 10)])
        let draft = ledger.draft(editing: entry)
        #expect(draft.id == entry.id && draft.kind == .transfer && draft.day == today)
        #expect(draft.amount == Money(rupees: 500) && draft.fee == Money(rupees: 5))
        #expect(draft.accountID == Sample.bank && draft.toAccountID == Sample.savings)
        #expect(draft.note == "Rent share" && draft.details == "For December")
        // Added before the bank's figure was confirmed, but after the other one's.
        #expect(draft.isInFromFigure)
        #expect(!draft.isInToFigure)
    }

    // MARK: What it changes

    @Test func saysWhatEachAccountWillHave() {
        let ledger = Sample.ledger([], [Sample.confirmed(.account(Sample.bank), rupees: 1_000), Sample.confirmed(.account(Sample.soloCard), rupees: 70_000)])
        #expect(ledger.outcome(of: Sample.spend(300), .from, on: today) == .becomes(Money(rupees: 700)))
        #expect(ledger.outcome(of: Sample.spend(300, from: Sample.soloCard), .from, on: today) == .becomes(Money(rupees: 69_700)))
        let bill = Sample.transfer(400, from: Sample.bank, to: Sample.soloCard, fee: 10)
        #expect(ledger.outcome(of: bill, .from, on: today) == .becomes(Money(rupees: 590)))
        #expect(ledger.outcome(of: bill, .to, on: today) == .becomes(Money(rupees: 70_400)))
        #expect(ledger.outcome(of: Sample.spend(1, from: Sample.savings), .from, on: today) == nil)
        #expect(ledger.outcome(of: Sample.spend(1), .to, on: today) == nil)
    }

    @Test func saysWhenTheBalanceDoesNotMove() {
        let checkpoint = Sample.confirmed(.account(Sample.bank), rupees: 1_000)
        let ledger = Sample.ledger([], [checkpoint])
        #expect(ledger.outcome(of: Sample.spend(300, day: Day(2026, 12, 22)), .from, on: today) == .alreadyIn(Money(rupees: 1_000)))
        #expect(ledger.outcome(of: Sample.spend(300, day: Day(2026, 12, 24)), .from, on: today) == .later(Money(rupees: 1_000)))
        var ticked = Sample.spend(300)
        ticked.fromChoice = InclusionChoice(checkpointID: checkpoint.id, isIncluded: true)
        #expect(ledger.outcome(of: ticked, .from, on: today) == .alreadyIn(Money(rupees: 1_000)))
    }

    @Test func cardOnASharedLimitUsesTheSharedFigure() {
        let ledger = Sample.ledger([], [Sample.confirmed(.limitGroup(Sample.shared), rupees: 150_000)])
        #expect(ledger.target(for: Sample.cardB) == .limitGroup(Sample.shared))
        #expect(ledger.target(for: Sample.bank) == .account(Sample.bank))
        #expect(ledger.outcome(of: Sample.spend(500, from: Sample.cardB), .from, on: today) == .becomes(Money(rupees: 149_500)))
    }

    @Test func previewOfAnEditReplacesTheOldEntry() {
        let old = Sample.spend(300)
        var edited = old
        edited.amount = Money(rupees: 500)
        let ledger = Sample.ledger([old], [Sample.confirmed(.account(Sample.bank), rupees: 1_000)])
        #expect(ledger.adding(edited).entries == [edited])
        #expect(ledger.outcome(of: edited, .from, on: today) == .becomes(Money(rupees: 500)))
        edited.day = Day(2026, 12, 24)
        #expect(ledger.outcome(of: edited, .from, on: today) == .later(Money(rupees: 1_000)))
    }

    // MARK: Month list

    @Test func listsAMonthByDayNewestFirst() {
        let early = Sample.spend(100, created: Sample.at(9)), late = Sample.spend(50, created: Sample.at(21))
        var refund = Sample.spend(30, created: Sample.at(12))
        refund.kind = .refund
        var salary = Sample.spend(900, day: Day(2026, 12, 1))
        salary.kind = .income
        let days = Sample.ledger([
            early, late, refund, salary,
            Sample.transfer(500, from: Sample.bank, to: Sample.savings, fee: 5, day: Day(2026, 12, 1), created: Sample.at(9)),
            Sample.spend(70, from: Sample.family, day: Day(2026, 12, 2)),
            Sample.spend(1, day: Day(2026, 11, 30)),
        ]).days(in: today.inMonth)
        #expect(days.map(\.day) == [today, Day(2026, 12, 2), Day(2026, 12, 1)])
        #expect(days[0].entries.map(\.id) == [late.id, refund.id, early.id])
        #expect(days.map(\.spent) == [120, 0, 5].map { Money(rupees: $0) })
        #expect(days.map(\.received) == [0, 0, 900].map { Money(rupees: $0) })
    }

    @Test func suggestsNotesFromEveryEntry() {
        var old = Sample.spend(1), new = Sample.spend(1)
        (old.note, old.isImported, new.note) = ("Milk (2/6)", true, "Milkshake")
        #expect(NoteIndex(entries: [old, new, Sample.spend(1)]).suggestions(for: "mil").map(\.text).sorted() == ["Milk", "Milkshake"])
    }
}
