import Foundation
import Testing
@testable import MoneyCore

@Suite struct EMITests {
    let today = Sample.today
    let solo = CreditLine.ID.account(Sample.soloCard)
    /// Two days before `today`, so a purchase today counts on top of it.
    let confirmed = Sample.confirmed(.account(Sample.soloCard), rupees: 70_000, day: 21)

    func phone(_ rupees: Int64 = 60_000, on card: UUID = Sample.soloCard, day: Day = Sample.today, created: Date? = nil, terms: EMITerms = EMITerms(count: 12)) -> EMIPlan {
        var purchase = Sample.spend(rupees, from: card, day: day, created: created, category: Sample.shoes)
        (purchase.note, purchase.details) = ("Phone", "Blue one")
        return EMIPlan(buying: purchase, terms: terms)
    }

    func ledger(_ plan: EMIPlan, _ entries: [LedgerEntry] = [], _ checkpoints: [Checkpoint] = [], on day: Day = Sample.today) -> Ledger {
        Sample.ledger(entries + plan.missingEntries(posted: [], through: day), checkpoints, plans: [plan])
    }

    // MARK: Terms

    @Test func splitsEvenlyAndStartsAMonthLater() {
        let plan = phone(25_000, terms: EMITerms(count: 6))
        #expect(plan.instalmentAmount == Money(rupees: 4_166, paise: 66))
        #expect(plan.firstDay == Day(2027, 1, 23))
        #expect(plan.instalments.map(\.amount).sum() == Money(rupees: 25_000))
        #expect(plan.interest == .zero)
        #expect(plan.terms == EMITerms(count: 6))
    }

    @Test func keepsWhatTheBankCharges() {
        let terms = EMITerms(count: 12, instalment: Money(rupees: 5_415), firstDay: Day(2027, 1, 5))
        let plan = phone(terms: terms)
        #expect(plan.interest == Money(rupees: 4_980))
        #expect(plan.instalments.map(\.amount).sum() == Money(rupees: 64_980))
        #expect(plan.terms == terms)
    }

    @Test func aPlanRemembersThePurchase() {
        let plan = phone()
        let purchase = plan.purchase
        #expect(purchase.id == plan.id && purchase.kind == .expense && purchase.day == today && purchase.amount == Money(rupees: 60_000))
        #expect(purchase.accountID == Sample.soloCard && purchase.categoryID == Sample.shoes && purchase.note == "Phone" && purchase.details == "Blue one")
        #expect(purchase.isEMIPurchase && !purchase.isInstalment)
        #expect(EMIPlan(buying: purchase, terms: plan.terms) == plan)
        let instalment = plan.missingEntries(posted: [], through: Day(2027, 1, 23))[0]
        #expect(instalment.isInstalment && !instalment.isEMIPurchase && instalment.details == "Blue one")
        #expect(!Sample.spend(5).isInstalment && !Sample.spend(5).isEMIPurchase)
    }

    @Test func knowsWhatIsStillToCome() {
        let plan = phone(terms: EMITerms(count: 12, firstDay: today))
        #expect(plan.instalments(after: today).count == 11)
        #expect(plan.instalments(after: today).first?.day == Day(2027, 1, 23))
        #expect(plan.instalments(after: today.adding(days: -1)).count == 12)
        #expect(plan.instalments(after: Day(2030, 1, 1)).isEmpty)
    }

    // MARK: Spending

    /// The full price shows on the day it was bought, but only instalments are spending.
    @Test func thePurchaseIsListedButNotSpent() throws {
        let plan = phone(day: Day(2026, 12, 20), terms: EMITerms(count: 12, firstDay: today))
        let ledger = ledger(plan)
        #expect(ledger.activity.count == 2 && ledger.entries.count == 1)
        #expect(ledger.spending(in: today.inMonth).total == Money(rupees: 5_000))
        #expect(ledger.spending(in: today.inMonth).byCategory == [Sample.shoes: Money(rupees: 5_000)])
        let days = ledger.days(in: today.inMonth)
        #expect(days.map(\.day) == [today, Day(2026, 12, 20)])
        #expect(days.map(\.spent) == [Money(rupees: 5_000), .zero])
        #expect(days.last?.entries == [plan.purchase])
    }

    /// A phone flown to an earlier time zone may already have the instalment of "tomorrow".
    @Test func anInstalmentAlreadyPostedIsNotStillDue() {
        let plan = phone(day: Day(2026, 12, 1), terms: EMITerms(count: 12, firstDay: Day(2026, 12, 24)))
        #expect(ledger(plan).emiStillDue(after: today) == Money(rupees: 5_000))
        #expect(ledger(plan, on: Day(2026, 12, 24)).emiStillDue(after: today) == .zero)
    }

    /// Buying something avoidable is still spending, also when it is paid later. The instalments aren't.
    @Test func buyingBreaksAStreakAndInstalmentsDoNot() {
        let bought = Day(2026, 12, 20)
        let ledger = ledger(phone(day: bought, terms: EMITerms(count: 12, firstDay: today)))
        #expect(ledger.streakDays(ignoring: []).breaking == [bought])
        #expect(ledger.streakDays(ignoring: []).answered == [bought])
        #expect(ledger.streakDays(ignoring: [Sample.shoes]).breaking.isEmpty)
        #expect(ledger.streakBreakers(on: bought, categories: CategoryTree()).map(\.amount) == [Money(rupees: 60_000)])
        #expect(ledger.streakBreakers(on: today, categories: CategoryTree()).isEmpty)
    }

    // MARK: Card

    @Test func aCardInAGroupOwesOnlyItsInstalments() {
        let owed = Sample.confirmed(.cardOwed(Sample.cardA), rupees: 1_000, day: 21)
        let ledger = ledger(phone(on: Sample.cardA, terms: EMITerms(count: 12, firstDay: today)), [], [owed])
        #expect(ledger.amountOwed(onGroupedCard: Sample.cardA, on: today) == Money(rupees: 6_000))
    }

    /// It posts by itself, so when the plan was added says nothing about the figure of that day.
    @Test func anInstalmentOnTheConfirmedDayIsInThatFigure() throws {
        let plan = phone(day: Day(2026, 11, 23), created: Sample.at(22), terms: EMITerms(count: 12, instalment: Money(rupees: 5_415), firstDay: today))
        let line = try #require(ledger(plan, [], [Sample.confirmed(.account(Sample.soloCard), rupees: 30_000)]).creditLine(solo, on: today))
        #expect(line.left == Money(rupees: 30_000))
        #expect(line.emiToCome == Money(rupees: 55_000))
        #expect(line.dues == Money(rupees: 15_000))
    }

    /// Some banks don't block the whole price, so the figure they show can be less than what is still to come.
    @Test func aLimitThatDoesNotHoldTheEMIOwesNothingLess() throws {
        let plan = phone(day: Day(2026, 11, 23), created: Sample.at(22), terms: EMITerms(count: 12, firstDay: today))
        let ledger = ledger(plan, [], [Sample.confirmed(.account(Sample.soloCard), rupees: 90_000)])
        let line = try #require(ledger.creditLine(solo, on: today))
        #expect(line.used == Money(rupees: 10_000))
        #expect(line.emiToCome == Money(rupees: 55_000))
        #expect(line.dues == .zero)
        #expect(!line.holdsEMI)
        #expect(ledger.homeTotals(on: today).cardDues == .zero)
    }

    @Test(arguments: [(used: 0, toCome: 0, dues: 0, holds: true), (-500, 0, -500, true), (-500, 1_000, -500, false),
                      (1_000, 1_000, 0, true), (1_500, 1_000, 500, true), (999, 1_000, 0, false)])
    func duesLeaveOutWhatIsStillToCome(used: Int64, toCome: Int64, dues: Int64, holds: Bool) {
        let line = CreditLine(id: solo, limit: Money(rupees: 9_000), used: Money(rupees: used), emiToCome: Money(rupees: toCome))
        #expect(line.dues == Money(rupees: dues))
        #expect(line.holdsEMI == holds)
    }

    @Test func effectsOnTheLimit() {
        let plan = phone(terms: EMITerms(count: 12, instalment: Money(rupees: 5_415), firstDay: today))
        let ledger = ledger(plan)
        #expect(ledger.effect(of: plan.purchase, on: [Sample.soloCard]) == Money(rupees: -60_000))
        #expect(ledger.effect(of: ledger.entries[0], on: [Sample.soloCard]) == Money(rupees: -415))
    }

    /// The price can be left out while confirming. An instalment only moves its interest, which nobody can tick off.
    @Test func confirmingAsksAboutThePurchaseOnly() throws {
        let plan = phone(day: Day(2026, 12, 22), terms: EMITerms(count: 12, instalment: Money(rupees: 5_415), firstDay: today))
        let items = ledger(plan, [], [confirmed]).reviewItems(for: .account(Sample.soloCard), on: today)
        #expect(items.map(\.entry) == [plan.purchase])
        #expect(items.first?.effect == Money(rupees: -60_000))
    }

    // MARK: Before saving

    @Test func previewShowsWhatIsLeftOnTheCard() {
        let empty = Sample.ledger([], [confirmed])
        #expect(empty.outcome(of: phone(), on: today) == .becomes(Money(rupees: 10_000)))
        #expect(empty.outcome(of: phone(day: Day(2026, 11, 1)), on: today) == .alreadyIn(Money(rupees: 70_000)))
        #expect(empty.outcome(of: phone(day: Day(2026, 12, 25)), on: today) == .later(Money(rupees: 70_000)))
        #expect(Sample.ledger().outcome(of: phone(), on: today) == nil)
    }

    @Test func turningAPurchaseIntoEMIAndBackCountsItOnce() throws {
        let purchase = Sample.spend(60_000, from: Sample.soloCard, category: Sample.shoes)
        let plan = EMIPlan(buying: purchase, terms: EMITerms(count: 12, firstDay: today))
        let before = Sample.ledger([purchase], [confirmed])
        #expect(before.outcome(of: plan, on: today) == .becomes(Money(rupees: 10_000)))
        let after = before.adding(plan, on: today)
        #expect(after.entries.map(\.amount) == [Money(rupees: 5_000)] && after.plans == [plan])
        // Changing the plan replaces its instalments.
        var shorter = plan
        shorter.count = 6
        #expect(after.adding(shorter, on: today.adding(months: 1)).entries.count == 2)
        #expect(after.adding(shorter, on: today).plans == [shorter])
        let back = after.adding(purchase)
        #expect(back.entries == [purchase] && back.plans.isEmpty)
        #expect(after.outcome(of: purchase, .from, on: today) == .becomes(Money(rupees: 10_000)))
    }

    @Test func aNewPurchaseStartsOnACard() {
        let empty = Sample.ledger()
        #expect(empty.emiDraft(on: today).accountID == Sample.soloCard)
        #expect(empty.emiDraft(on: today).emi == EMITerms())
        #expect(empty.emiDraft(on: today).kind == .expense)
        #expect(ledger(phone(on: Sample.cardB)).emiDraft(on: today).accountID == Sample.cardB)
        #expect(Ledger(accounts: [Account(name: "Bank", group: .bank)]).emiDraft(on: today).accountID == nil)
    }

    /// Instalments post by themselves, so they don't say which account is used most.
    @Test func instalmentsDoNotChooseTheNextAccount() {
        let plan = phone(created: Sample.at(22), terms: EMITerms(count: 12, firstDay: today))
        #expect(ledger(plan, [Sample.spend(5, from: Sample.savings)]).draft(.expense, on: today).accountID == Sample.savings)
    }

    @Test func editingBringsBackTheTerms() {
        let terms = EMITerms(count: 9, instalment: Money(rupees: 7_000))
        let plan = phone(terms: terms)
        let draft = ledger(plan).draft(editing: plan.purchase)
        #expect(draft.id == plan.id && draft.amount == Money(rupees: 60_000) && draft.note == "Phone" && draft.details == "Blue one")
        #expect(draft.emi == terms)
        #expect(Sample.ledger().draft(editing: Sample.spend(5)).emi == nil)
    }

    @Test func aNoteCountsOnceForAllInstalments() {
        let plan = phone(day: Day(2026, 1, 1), terms: EMITerms(count: 12))
        var twice = [Sample.spend(5), Sample.spend(5)]
        for index in twice.indices { twice[index].note = "Phone case" }
        let notes = NoteIndex(entries: ledger(plan, twice).activity)
        #expect(notes.suggestions(for: "pho").map(\.text) == ["Phone case", "Phone"])
    }
}
