import Foundation
import Testing
@testable import MoneyCore

@Suite struct SharedLimitTests {
    let tomorrow = Day(2026, 12, 24)
    let red = Account(name: "City Red Card", group: .creditCard, creditLimit: Money(rupees: 100_000))
    let blue = Account(name: "City Blue Card", group: .creditCard, creditLimit: Money(rupees: 100_000))

    private func ledger(_ cards: [Account], groups: [LimitGroup] = [], _ entries: [LedgerEntry] = [], _ checkpoints: [Checkpoint] = []) -> Ledger {
        Ledger(accounts: cards, groups: groups, entries: entries, checkpoints: checkpoints)
    }

    // MARK: What the app fills in

    /// The bank shows the same figure on every card, so the newest one counts for all of them, with what was spent on any of them since.
    @Test func theNewestFigureCountsForEveryCard() {
        let known = ledger([red, blue], [
            Sample.spend(500, from: red.id, day: tomorrow), Sample.spend(1_000, from: blue.id, day: tomorrow), Sample.spend(9_000, from: blue.id, day: Day(2026, 12, 21)),
        ], [Sample.confirmed(.account(red.id), rupees: 70_000), Sample.confirmed(.account(blue.id), rupees: 85_000, day: 20)]).sharedLimit(of: [red.id, blue.id], on: tomorrow)
        #expect(known.group == nil)
        #expect(known.name == "City cards")
        #expect(known.limit == Money(rupees: 100_000))
        #expect(known.used == Money(rupees: 31_500))
    }

    /// An entry the bank hadn't processed at the last confirmation still counts.
    @Test func pendingEntriesStillCount() {
        let confirmed = Sample.confirmed(.account(red.id), rupees: 70_000)
        var pending = Sample.spend(2_000, from: red.id, created: Sample.at(9))
        pending.fromChoice = InclusionChoice(checkpointID: confirmed.id, isIncluded: false)
        #expect(ledger([red, blue], [pending], [confirmed]).sharedLimit(of: [red.id, blue.id], on: tomorrow).used == Money(rupees: 32_000))
    }

    /// With different limits, the biggest is taken for the shared one. What is left of a smaller one says nothing about it.
    @Test func aSmallerLimitSaysNothingAboutTheSharedOne() {
        var small = blue
        small.creditLimit = Money(rupees: 40_000)
        let known = ledger([red, small], [], [Sample.confirmed(.account(small.id), rupees: 30_000)]).sharedLimit(of: [red.id, small.id], on: tomorrow)
        #expect(known.limit == Money(rupees: 100_000))
        #expect(known.used == nil)
    }

    @Test func nothingIsFilledInWithoutALimit() {
        let new = Account(name: "First Card", group: .creditCard), other = Account(name: "Second Card", group: .creditCard)
        let known = ledger([new, other]).sharedLimit(of: [new.id, other.id], on: tomorrow)
        #expect(known.limit == nil && known.used == nil)
        #expect(known.name == "First and Second")
    }

    /// A card that joins brings what was spent on it since the shared figure was confirmed.
    @Test func aCardJoinsTheLimitThatIsThere() {
        let group = LimitGroup(name: "My cards", limit: Money(rupees: 150_000))
        var shared = red
        shared.limitGroupID = group.id
        let ledger = ledger([blue, shared], groups: [group], [Sample.spend(1_000, from: blue.id, day: tomorrow)],
                            [Sample.confirmed(.limitGroup(group.id), rupees: 120_000), Sample.confirmed(.account(blue.id), rupees: 90_000, hour: 22)])
        let known = ledger.sharedLimit(of: [red.id, blue.id], on: tomorrow)
        #expect(known.group == group)
        #expect(known.name == "My cards")
        #expect(known.limit == Money(rupees: 150_000))
        #expect(known.used == Money(rupees: 31_000))
    }

    /// The limit that is being changed stays, also when another card brings its own along.
    @Test func theOpenedLimitIsKept() {
        let first = LimitGroup(name: "First", limit: Money(rupees: 50_000)), second = LimitGroup(name: "Second", limit: Money(rupees: 90_000))
        var (a, b) = (red, blue)
        (a.limitGroupID, b.limitGroupID) = (first.id, second.id)
        let ledger = ledger([a, b], groups: [first, second])
        #expect(ledger.sharedLimit(of: [a.id, b.id], keeping: second.id, on: tomorrow).group == second)
        #expect(ledger.sharedLimit(of: [a.id, b.id], on: tomorrow).group == first)
        // Also after its own cards were unticked.
        #expect(ledger.sharedLimit(of: [a.id], keeping: second.id, on: tomorrow).group == second)
    }

    /// What is used stays the same when the limit is corrected, so what is left moves along.
    @Test func whatIsLeftFollowsTheLimit() {
        let known = SharedLimit(group: nil, name: "City cards", limit: Money(rupees: 100_000), used: Money(rupees: 30_000))
        #expect(known.left == Money(rupees: 70_000))
        #expect(known.left(of: Money(rupees: 150_000)) == Money(rupees: 120_000))
        #expect(known.left(of: Money(rupees: 10_000)) == nil)
        #expect(known.left(of: nil) == nil)
        #expect(SharedLimit(group: nil, name: "", limit: Money(rupees: 1), used: nil).left == nil)
    }

    /// A name the app made changes with the cards. One the user typed stays.
    @Test(arguments: [("Green and Travel", "Green Card and 2 more"), ("My cards", "My cards")]) func theNameFollowsTheCards(now: String, then: String) {
        let group = LimitGroup(name: now, limit: Money(rupees: 90_000))
        let cards = ["Green Card", "Travel Card"].map { Account(name: $0, group: .creditCard, limitGroupID: group.id) } + [red]
        let ledger = ledger(cards, groups: [group])
        #expect(ledger.sharedLimit(of: Set(cards.map(\.id)), on: tomorrow).name == then)
        #expect(ledger.sharedLimit(of: ledger.cardsSharing(with: cards[0].id), on: tomorrow).name == now)
    }

    // MARK: Which cards

    @Test func aCardBringsThoseItSharesWith() {
        let ledger = Sample.ledger()
        #expect(ledger.cardsSharing(with: Sample.cardA) == [Sample.cardA, Sample.cardB, Sample.cardC, Sample.cardD])
        #expect(ledger.cardsSharing(with: Sample.soloCard) == [Sample.soloCard])
    }

    @Test func aPageFollowsItsCard() {
        let ledger = Sample.ledger()
        #expect(ledger.lineNow(.account(Sample.soloCard)) == .account(Sample.soloCard))
        #expect(ledger.lineNow(.account(Sample.cardA)) == .limitGroup(Sample.shared))
        #expect(ledger.lineNow(.limitGroup(Sample.shared)) == .limitGroup(Sample.shared))
        #expect(ledger.lineNow(.limitGroup(UUID())) == nil)
        #expect(ledger.lineNow(.account(UUID())) == nil)
    }

    // MARK: Its name

    @Test(arguments: [
        (["City Red Card", "City Blue Card"], "City cards"),
        (["City Bank Red", "city bank Blue", "City Bank Gold"], "City Bank cards"),
        (["City Credit Card", "City Credit Card 2"], "City cards"),
        (["City", "City Gold"], "City cards"),
        (["Green Card", "Travel Card"], "Green and Travel"),
        (["Green Card", "Travel"], "Green Card and Travel"),
        (["Card A", "Card B"], "Card A and Card B"),
        (["Green Card", "Travel Card", "Fuel Card"], "Green Card and 2 more"),
        (["City Red", "Cityscape"], "City Red and Cityscape"),
        (["Green Card"], "Green Card"),
        ([], ""),
    ]) func nameFromTheCards(cards: [String], name: String) {
        #expect(LimitGroup.name(for: cards) == name)
    }

    @Test func similarNamesStartWithTheSameWord() {
        #expect(LimitGroup.areSimilar("City Red Card", "city Blue"))
        #expect(!LimitGroup.areSimilar("City Red Card", "Cityscape"))
        #expect(!LimitGroup.areSimilar("City Red Card", "Green City"))
        #expect(!LimitGroup.areSimilar("", ""))
    }
}
