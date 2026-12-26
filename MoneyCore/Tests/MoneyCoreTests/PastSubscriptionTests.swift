import Foundation
import Testing
@testable import MoneyCore

/// Today is 23 Dec 2026.
@Suite struct PastSubscriptionTests {
    let today = Sample.today

    func rule(_ price: Int64 = 99, _ frequency: Frequency = .monthly, next: Day = Day(2026, 12, 28), full: (Int64, Day)? = nil) -> RepeatRule {
        let entry = EntryTemplate(kind: .expense, amount: Money(rupees: price), accountID: Sample.bank, categoryID: Sample.food, note: "Music")
        let discount = full.map { Subscription.Discount(fullPrice: Money(rupees: $0.0), from: $0.1) }
        return RepeatRule(id: UUID(), createdAt: Sample.at(9), entry: entry, frequency: frequency, start: next, doneThrough: today,
                          subscription: Subscription(since: Day(2026, 9, 28), discount: discount, email: "me@example.com", notes: "Student offer"))
    }

    // MARK: Cancelling

    @Test func cancellingKeepsEveryDetail() throws {
        let music = rule(full: (199, Day(2027, 2, 28))), past = try #require(music.cancelled(on: today))
        #expect(past.id == music.id && past.name == "Music" && past.since == Day(2026, 9, 28) && past.cancelled == today && past.paidUntil == Day(2026, 12, 28))
        #expect(past.price == Money(rupees: 99) && past.renewalPrice == Money(rupees: 199) && past.frequency == .monthly)
        #expect(past.email == "me@example.com" && past.notes == "Student offer" && past.accountID == Sample.bank && past.categoryID == Sample.food)
    }

    @Test func aPriceThatStaysIsNoRenewalPrice() { #expect(rule().cancelled(on: today)?.renewalPrice == nil) }

    @Test func anOrdinaryRepeatHasNoHistory() {
        var rent = rule()
        rent.subscription = nil
        #expect(rent.cancelled(on: today) == nil)
    }

    // MARK: The list

    @Test func theLastOneThatEndedIsFirst() {
        func past(_ name: String, _ since: Day, cancelled: Day? = nil, paidUntil: Day? = nil) -> PastSubscription {
            PastSubscription(name: name, since: since, cancelled: cancelled, paidUntil: paidUntil, price: .zero)
        }
        let all = [past("Only a start", Day(2023, 1, 30)), past("Cancelled", Day(2022, 1, 1), cancelled: Day(2023, 7, 25), paidUntil: Day(2024, 7, 26)),
                   past("Ran out", Day(2020, 1, 1), paidUntil: Day(2025, 8, 21))]
        #expect(all.lastEndedFirst.map(\.name) == ["Ran out", "Cancelled", "Only a start"])
    }

    @Test func checksWhatWasTyped() throws {
        var past = PastSubscription(name: "  Video ", since: Day(2025, 1, 10), cancelled: Day(2025, 3, 1), price: .zero, email: " me@example.com ", notes: " Offer\n")
        let good = try past.checked()
        #expect(good.name == "Video" && good.email == "me@example.com" && good.notes == "Offer")
        past.cancelled = Day(2025, 1, 9)
        #expect(throws: SubscriptionProblem.endedBeforeItStarted) { try past.checked() }
        (past.cancelled, past.paidUntil) = (nil, Day(2025, 1, 9))
        #expect(throws: SubscriptionProblem.endedBeforeItStarted) { try past.checked() }
        (past.paidUntil, past.name) = (nil, " ")
        #expect(throws: SubscriptionProblem.nameMissing) { try past.checked() }
    }

    // MARK: Starting again

    @Test func startsAgainWithEverythingFilledIn() {
        let ledger = Ledger(accounts: Sample.accounts, groups: Sample.groups)
        var past = PastSubscription(name: "Video", since: Day(2025, 1, 10), price: Money(rupees: 49), renewalPrice: Money(rupees: 149), frequency: .yearly,
                                    email: "me@example.com", notes: "Offer", accountID: Sample.savings, categoryID: Sample.food)
        let draft = ledger.newSubscription(again: past, on: today)
        #expect(draft.isNew && draft.id != past.id && draft.name == "Video" && draft.since == today && draft.next == nil && !draft.hasDiscount)
        // The offer is over, so it costs the renewal price now.
        #expect(draft.price == Money(rupees: 149) && draft.frequency == .yearly && draft.email == "me@example.com" && draft.notes == "Offer")
        #expect(draft.accountID == Sample.savings && draft.categoryID == Sample.food)
        // Paid once, for nothing, from an account that is gone.
        (past.price, past.renewalPrice, past.frequency, past.accountID) = (.zero, nil, nil, UUID())
        let other = ledger.newSubscription(again: past, on: today)
        #expect(other.price == nil && other.frequency == .monthly && other.accountID == ledger.newSubscription(on: today).accountID)
    }

    // MARK: Free at first

    @Test func nothingIsAddedWhileItIsFree() {
        // Free until 28 Feb.
        var trial = rule(0, full: (199, Day(2027, 2, 28)))
        #expect(trial.entries(through: Day(2027, 3, 31)).map(\.day) == [Day(2027, 2, 28), Day(2027, 3, 28)])
        #expect(trial.currentAmount == .zero && trial.renewal == Day(2027, 2, 28) && trial.renewalAmount == Money(rupees: 199))
        // Its free days pass like any others, or else the next payment would stay in the past.
        let ledger = Ledger(accounts: Sample.accounts, groups: Sample.groups, repeats: [trial]), due = ledger.dueRepeats(on: Day(2026, 12, 28))
        #expect(due.entries.isEmpty && due.rules.map(\.next) == [Day(2027, 1, 28)])
        #expect(ledger.stillToCome(after: today).count == 0)
        #expect(ledger.subscriptionTotals.perYear == .zero && ledger.subscriptionTotals.perYearLater == Money(rupees: 199 * 12))
        // An ordinary repeating entry can't be free.
        #expect(trial.withoutSubscription.entry.amount == Money(rupees: 199))
        trial.doneThrough = Day(2027, 2, 28)
        #expect(trial.currentAmount == Money(rupees: 199))
    }

    @Test func theFormTakesAFreeStart() throws {
        var draft = Ledger(accounts: Sample.accounts, groups: Sample.groups).newSubscription(on: today)
        (draft.name, draft.price, draft.accountID, draft.next) = ("Chat", .zero, Sample.bank, Day(2027, 1, 24))
        (draft.email, draft.notes) = (" me@example.com ", " One month free ")
        #expect(throws: SubscriptionProblem.priceMissing) { try draft.rule(replacing: nil, now: Sample.at(12), today: today) }
        (draft.hasDiscount, draft.fullPrice) = (true, Money(rupees: 1_999))
        let rule = try draft.rule(replacing: nil, now: Sample.at(12), today: today)
        #expect(rule.currentAmount == .zero && rule.renewal == Day(2027, 1, 24) && rule.renewalAmount == Money(rupees: 1_999))
        #expect(rule.subscription?.email == "me@example.com" && rule.subscription?.notes == "One month free")
        // Opened again, it is the same.
        let again = Ledger(accounts: Sample.accounts, groups: Sample.groups, repeats: [rule]).draft(subscription: rule)
        #expect(try again.rule(replacing: rule, now: Sample.at(13), today: today) == rule)
    }
}
