import Foundation
import Testing
@testable import MoneyCore

/// Today is 23 Dec 2026.
@Suite struct SubscriptionTests {
    let today = Sample.today

    /// ₹99 on the 28th of each month, unless said otherwise.
    func music(_ price: Int64 = 99, _ frequency: Frequency = .monthly, next: Day = Day(2026, 12, 28), since: Day = Day(2026, 9, 28), full: (Int64, Day)? = nil,
               from account: UUID = Sample.bank, note: String = "Music", through: Day = Sample.today) -> RepeatRule {
        let entry = EntryTemplate(kind: .expense, amount: Money(rupees: price), accountID: account, categoryID: Sample.food, note: note)
        let discount = full.map { Subscription.Discount(fullPrice: Money(rupees: $0.0), from: $0.1) }
        return RepeatRule(id: UUID(), createdAt: Sample.at(9), entry: entry, frequency: frequency, start: next, doneThrough: through, subscription: Subscription(since: since, discount: discount))
    }

    func ledger(_ rules: [RepeatRule], hidden: Set<UUID> = [], plans: [EMIPlan] = []) -> Ledger {
        let accounts = Sample.accounts.map { account in
            var account = account
            account.isHidden = hidden.contains(account.id)
            return account
        }
        return Ledger(accounts: accounts, groups: Sample.groups, plans: plans, repeats: rules)
    }

    func rupees(_ amounts: [Int64]) -> [Money] { amounts.map { Money(rupees: $0) } }

    // MARK: The price

    @Test func withoutADiscountEveryPaymentCostsTheSame() {
        let music = music()
        #expect(music.entries(through: Day(2027, 2, 28)).map(\.amount) == rupees([99, 99, 99]))
        #expect(music.discountEnd == nil && music.currentAmount == Money(rupees: 99))
        #expect(music.renewal == Day(2026, 12, 28) && music.renewalAmount == Money(rupees: 99))
    }

    @Test func theFullPriceStartsWithItsFirstPayment() {
        // The full price starts between two payments, so the one after it is the first to cost more.
        for day in [Day(2027, 1, 29), Day(2027, 2, 10), Day(2027, 2, 28)] {
            let music = music(full: (199, day))
            #expect(music.entries(through: Day(2027, 3, 31)).map(\.amount) == rupees([99, 99, 199, 199]))
            #expect(music.next == Day(2026, 12, 28) && music.nextAmount == Money(rupees: 99))
            #expect(music.renewal == Day(2027, 2, 28) && music.renewalAmount == Money(rupees: 199))
            #expect(music.discountEnd == Day(2027, 2, 28) && music.currentAmount == Money(rupees: 99))
        }
    }

    @Test func aCheapFirstYearRenewsWithTheNextPayment() {
        let video = music(999, .yearly, next: Day(2027, 1, 10), since: Day(2026, 1, 10), full: (1_499, Day(2027, 1, 10)))
        #expect(video.currentAmount == Money(rupees: 999) && video.nextAmount == Money(rupees: 1_499))
        #expect(video.renewal == Day(2027, 1, 10) && video.renewalAmount == Money(rupees: 1_499) && video.discountEnd == Day(2027, 1, 10))
    }

    @Test func afterTheFirstFullPaymentTheDiscountIsOver() {
        var music = music(full: (199, Day(2027, 1, 20)))
        music.doneThrough = Day(2027, 1, 27)
        // The day has passed, but nothing was paid at the full price yet.
        #expect(music.discountEnd == Day(2027, 1, 28) && music.currentAmount == Money(rupees: 99))
        music.doneThrough = Day(2027, 1, 28)
        #expect(music.discountEnd == nil && music.currentAmount == Money(rupees: 199))
        #expect(music.renewal == Day(2027, 2, 28) && music.renewalAmount == Money(rupees: 199))
    }

    @Test func anOrdinaryRepeatHasTheSamePriceEveryDay() {
        var rent = music(12_000)
        rent.subscription = nil
        #expect(rent.amount(on: today) == Money(rupees: 12_000) && rent.currentAmount == Money(rupees: 12_000) && rent.renewal == rent.next)
        #expect(ledger([rent, music()]).subscriptions.map(\.entry.note) == ["Music"])
    }

    @Test func theBudgetKeepsThePriceOfThatDay() {
        let ledger = ledger([music(full: (199, Day(2026, 12, 28)))])
        #expect(ledger.stillDue(after: today) == Money(rupees: 199))
        #expect(ledger.stillToCome(after: today).spent == Money(rupees: 199))
        #expect(ledger.dueRepeats(on: Day(2026, 12, 28)).entries.map(\.amount) == rupees([199]))
    }

    // MARK: What is coming up

    @Test(arguments: [(.daily, 0), (.weekdays, 0), (.weekends, 0), (.weekly, 3), (.twoWeekly, 7), (.fourWeekly, 7), (.monthly, 7), (.monthEnd, 7), (.yearly, 7)] as [(Frequency, Int)])
    func neverWarnsEarlierThanHalfway(frequency: Frequency, days: Int) { #expect(frequency.warningDays(7) == days) }

    @Test func warnsWithinSevenDays() {
        let music = music()
        for (day, isSoon) in [(Day(2026, 12, 20), false), (Day(2026, 12, 21), true), (Day(2026, 12, 27), true)] {
            #expect(!ledger([music]).renewingSoon(within: 7, on: day).isEmpty == isSoon)
        }
        #expect(ledger([music]).renewingSoon(within: 3, on: Day(2026, 12, 24)).isEmpty)
        #expect(ledger([music], hidden: [Sample.bank]).renewingSoon(within: 7, on: today).isEmpty)
    }

    @Test func aCheapPaymentIsNoRenewalYet() {
        let music = music(full: (199, Day(2027, 2, 28)))
        #expect(ledger([music]).renewingSoon(within: 7, on: today).isEmpty)
        var later = music
        later.doneThrough = Day(2027, 2, 21)
        #expect(ledger([later]).renewingSoon(within: 7, on: Day(2027, 2, 21)) == [later])
    }

    @Test func theSoonestIsFirst() {
        let all = [music(next: Day(2026, 12, 29), note: "B"), music(next: Day(2026, 12, 24), note: "A"), music(next: Day(2027, 1, 15), note: "C")]
        #expect(ledger(all).renewingSoon(within: 7, on: today).map(\.entry.note) == ["A", "B"])
    }

    // MARK: Totals

    @Test func aMonthHoldsItsShareOfEach() {
        let all = [music(100), music(1_200, .yearly), music(300, .threeMonthly), music(120, .weekly), music(600, .sixMonthly)]
        // A year has 52 weeks: 52 times 120 is 6,240, so 520 a month.
        let totals = ledger(all).subscriptionTotals
        #expect(totals.count == 5 && totals.perMonth == Money(rupees: 100 + 100 + 100 + 520 + 100))
        #expect(totals.perYear == Money(rupees: 920 * 12) && totals.perMonthLater == totals.perMonth)
    }

    @Test func aYearIsNotRoundedMonthByMonth() {
        let totals = ledger([music(1_499, .yearly)]).subscriptionTotals
        #expect(totals.perYear == Money(rupees: 1_499) && totals.perMonth == Money(paise: 12_492))
    }

    @Test func tellsWhatItCostsAfterTheDiscounts() {
        let totals = ledger([music(full: (199, Day(2027, 2, 28))), music(50)]).subscriptionTotals
        #expect(totals.perMonth == Money(rupees: 149) && totals.perMonthLater == Money(rupees: 249))
    }

    @Test func familyAndHiddenAccountsStayOut() {
        let all = [music(100), music(200, from: Sample.family), music(400, from: Sample.savings)]
        let totals = ledger(all, hidden: [Sample.savings]).subscriptionTotals
        #expect(totals.count == 2 && totals.perMonth == Money(rupees: 100) && totals.hasFamily)
        #expect(!ledger([music()]).subscriptionTotals.hasFamily)
    }

    // MARK: The form

    func draft(_ change: (inout SubscriptionDraft) -> Void = { _ in }) -> SubscriptionDraft {
        var draft = ledger([]).newSubscription(on: today)
        (draft.name, draft.price, draft.accountID) = (" Music ", Money(rupees: 99), Sample.bank)
        change(&draft)
        return draft
    }

    @Test func aNewOneIsPaidTodayUnlessItStartedBefore() throws {
        let new = try draft().rule(replacing: nil, now: Sample.at(12), today: today)
        #expect(new.entry.note == "Music" && new.entry.kind == .expense && new.subscription == Subscription(since: today))
        #expect(new.next == today && new.entries(through: today).count == 1)

        let old = draft { $0.since = Day(2025, 8, 31) }
        #expect(old.nextDay(today: today) == Day(2026, 12, 31))
        // Still counted from the 31st, also after a short month.
        let rule = try old.rule(replacing: nil, now: Sample.at(12), today: today)
        #expect(rule.days(after: today, through: Day(2027, 3, 31)) == [Day(2026, 12, 31), Day(2027, 1, 31), Day(2027, 2, 28), Day(2027, 3, 31)])
        #expect(rule.entries(through: today).isEmpty)
    }

    @Test func aPickedNextPaymentCountsFromThere() throws {
        let trial = draft { $0.next = Day(2027, 1, 6) }
        let rule = try trial.rule(replacing: nil, now: Sample.at(12), today: today)
        #expect(rule.next == Day(2027, 1, 6) && rule.subscription?.since == today && rule.days(after: today, through: Day(2027, 2, 28)) == [Day(2027, 1, 6), Day(2027, 2, 6)])
        // Never one that has passed.
        #expect(draft { $0.next = Day(2026, 12, 1) }.nextDay(today: today) == today)
    }

    @Test func theFormKeepsTheDiscount() throws {
        let rule = try draft { ($0.hasDiscount, $0.fullPrice, $0.fullPriceFrom) = (true, Money(rupees: 199), Day(2027, 2, 1)) }.rule(replacing: nil, now: Sample.at(12), today: today)
        #expect(rule.subscription?.discount == Subscription.Discount(fullPrice: Money(rupees: 199), from: Day(2027, 2, 1)))
        // Without a day it starts with the next payment.
        let soon = try draft { ($0.since, $0.hasDiscount, $0.fullPrice) = (Day(2025, 12, 28), true, Money(rupees: 199)) }.rule(replacing: nil, now: Sample.at(12), today: today)
        #expect(soon.discountEnd == Day(2026, 12, 28))
        // Turned off again.
        #expect(try draft { $0.fullPrice = Money(rupees: 199) }.rule(replacing: nil, now: Sample.at(12), today: today).subscription?.discount == nil)
    }

    @Test func todaysPaymentStillHasTheDiscount() throws {
        let new = draft { ($0.hasDiscount, $0.fullPrice) = (true, Money(rupees: 199)) }
        #expect(new.fullPriceDay(today: today) == Day(2027, 1, 23))
        let rule = try new.rule(replacing: nil, now: Sample.at(12), today: today)
        #expect(rule.entries(through: Day(2027, 1, 31)).map(\.amount) == rupees([99, 199]))
    }

    @Test func saysWhatIsMissing() {
        func problem(_ change: (inout SubscriptionDraft) -> Void) -> SubscriptionProblem? {
            do { _ = try draft(change).rule(replacing: nil, now: Sample.at(12), today: today) } catch { return error as? SubscriptionProblem }
            return nil
        }
        #expect(problem { _ in } == nil)
        #expect(problem { $0.name = "  " } == .nameMissing)
        #expect(problem { $0.price = nil } == .priceMissing)
        #expect(problem { $0.price = .zero } == .priceMissing)
        #expect(problem { $0.accountID = nil } == .accountMissing)
        #expect(problem { $0.hasDiscount = true } == .fullPriceMissing)
        #expect(problem { ($0.hasDiscount, $0.fullPrice) = (true, Money(rupees: 99)) } == .fullPriceTooLow)
    }

    @Test func changingOneKeepsItsNextPayment() throws {
        let old = music(full: (199, Day(2027, 2, 28)))
        var draft = ledger([old]).draft(subscription: old)
        #expect(try draft.rule(replacing: old, now: Sample.at(12), today: today) == old)
        #expect(draft.price == Money(rupees: 99) && draft.hasDiscount && draft.fullPriceFrom == Day(2027, 2, 28) && draft.since == Day(2026, 9, 28))
        (draft.price, draft.since, draft.frequency) = (Money(rupees: 120), Day(2026, 8, 1), .threeMonthly)
        let new = try draft.rule(replacing: old, now: Sample.at(12), today: today)
        #expect(new.id == old.id && new.createdAt == old.createdAt && new.next == old.next && new.frequency == .threeMonthly)
        #expect(new.entry.amount == Money(rupees: 120) && new.subscription?.since == Day(2026, 8, 1))
        draft.next = Day(2027, 1, 3)
        #expect(try draft.rule(replacing: old, now: Sample.at(12), today: today).next == Day(2027, 1, 3))
        // Today is dealt with already, so it can't be added a second time.
        draft.next = today
        #expect(try draft.rule(replacing: old, now: Sample.at(12), today: today).next > today)
    }

    @Test func anEndedDiscountBecomesThePrice() {
        let old = music(next: Day(2026, 9, 28), full: (199, Day(2026, 11, 28)))
        #expect(old.next == Day(2026, 12, 28) && old.discountEnd == nil)
        let draft = ledger([old]).draft(subscription: old)
        #expect(draft.price == Money(rupees: 199) && !draft.hasDiscount && draft.fullPrice == nil)
    }

    @Test func aRepeatingEntryCanBecomeOne() throws {
        var gym = music(900, next: Day(2027, 1, 5))
        gym.subscription = nil
        let rule = try ledger([gym]).draft(subscription: gym).rule(replacing: gym, now: Sample.at(12), today: today)
        #expect(rule.subscription == Subscription(since: Day(2026, 12, 23)) && rule.next == gym.next && rule.entry == gym.entry)
    }

    /// It has one price from then on, so that is what the next payment really costs.
    @Test func asAnOrdinaryRepeatItKeepsThePriceOfTheNextPayment() {
        let storage = music(1_200, .yearly, next: Day(2027, 12, 23), full: (2_400, Day(2027, 12, 23)))
        #expect(storage.withoutSubscription.entries(through: Day(2027, 12, 31)).map(\.amount) == rupees([2_400]))
        // This one has two cheap payments left.
        #expect(music(full: (199, Day(2027, 2, 28))).withoutSubscription.nextAmount == Money(rupees: 99))
        #expect(music().withoutSubscription.subscription == nil && music().withoutSubscription.next == Day(2026, 12, 28))
    }

    // MARK: EMI

    func plan(_ rupees: Int64, months: Int, first: Day, card: UUID = Sample.soloCard, note: String) -> EMIPlan {
        EMIPlan(cardID: card, purchasePrice: Money(rupees: rupees * Int64(months)), instalmentAmount: Money(rupees: rupees), count: months, firstDay: first,
                purchaseDay: first.adding(months: -1), createdAt: Sample.at(9), note: note)
    }

    @Test func listsEveryEMI() {
        let plans = [plan(2_000, months: 6, first: Day(2026, 11, 20), note: "Phone"), plan(500, months: 3, first: Day(2026, 9, 5), note: "Chair"),
                     plan(1_000, months: 4, first: Day(2026, 12, 28), note: "Desk"), plan(700, months: 2, first: Day(2026, 12, 23), card: Sample.cardA, note: "Lamp"),
                     plan(900, months: 9, first: Day(2026, 12, 25), card: Sample.cardB, note: "Hidden")]
        let list = ledger([], hidden: [Sample.cardB], plans: plans).emis(on: today)
        #expect(list.running.map(\.note) == ["Desk", "Phone", "Lamp"] && list.finished.map(\.note) == ["Chair"])
        // The next instalment of each: 28 Dec, 20 Jan and 23 Jan.
        #expect(list.perMonth == Money(rupees: 3_700) && list.left == Money(rupees: 4_000 + 8_000 + 700))
        #expect(ledger([]).emis(on: today).running.isEmpty)
    }
}
