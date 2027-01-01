import Foundation
import Testing
@testable import MoneyCore

@Suite struct HomeLayoutTests {
    @Test func startsInTheUsualOrder() {
        #expect(HomeLayout().parts == [.bills, .budget, .regular, .loans, .accounts, .cards, .others, .family, .familyCards])
        #expect(HomeLayout().offHome.isEmpty)
    }

    @Test func isTheSameAfterSaving() throws {
        var layout = HomeLayout()
        layout.setOrder([.cards, .bills, .accounts])
        layout.toggle(.budget)
        #expect(HomeLayout(rawValue: layout.rawValue) == layout)
        #expect(layout.offHome == [.budget])
        layout.toggle(.budget)
        #expect(layout.offHome.isEmpty)
    }

    /// Family has nothing to show, so it isn't among the parts that were dragged.
    @Test func partsThatAreNotShownKeepTheirPlace() {
        var layout = HomeLayout()
        layout.setOrder([.cards, .budget, .accounts, .bills])
        #expect(layout.parts == [.cards, .budget, .regular, .loans, .accounts, .bills, .others, .family, .familyCards])
    }

    @Test func aPartFromAnotherVersionIsNoProblem() throws {
        let layout = try #require(HomeLayout(rawValue: "cards,-weather,cards,-budget,bills"))
        #expect(layout.parts == [.cards, .others, .family, .familyCards, .budget, .regular, .loans, .accounts, .bills])
        #expect(layout.offHome == [.budget])
        #expect(HomeLayout(rawValue: "") == HomeLayout())
    }
}

@Suite struct HomeCardTests {
    let solo = CreditLine.ID.account(Sample.soloCard), shared = CreditLine.ID.limitGroup(Sample.shared)

    func ledger(_ change: (inout [Account]) -> Void = { _ in }) -> Ledger {
        var accounts = Sample.accounts
        change(&accounts)
        return Ledger(accounts: accounts, groups: Sample.groups, entries: [], checkpoints: [])
    }

    @Test func eachPartHasItsOwnCards() {
        let ledger = ledger { $0.append(Account(name: "Parent Card", group: .creditCard, owner: .family)) }
        #expect(ledger.homeCards(.accounts).map(\.id) == [.account(Sample.bank), .account(Sample.savings)])
        #expect(ledger.homeCards(.others).map(\.id) == [.account(Sample.fund)])
        #expect(ledger.homeCards(.family).map(\.id) == [.account(Sample.family)])
        #expect(ledger.homeCards(.cards).map(\.id) == [solo, shared])
        #expect(ledger.homeCards(.cards).last?.accountIDs == [Sample.cardA, Sample.cardB, Sample.cardC, Sample.cardD])
        #expect(ledger.homeCards(.familyCards).count == 1)
        #expect(ledger.homeCards(.bills).isEmpty && ledger.homeCards(.budget).isEmpty)
    }

    @Test func aHiddenAccountHasNoCard() {
        let ledger = ledger { $0[1].isHidden = true; $0[5].isHidden = true }
        #expect(ledger.homeCards(.accounts).map(\.id) == [.account(Sample.bank)])
        #expect(ledger.homeCards(.cards).last?.accountIDs == [Sample.cardB, Sample.cardC, Sample.cardD])
    }

    /// Taking a card off Home only tidies the screen. The money is still there.
    @Test func offHomeStillCounts() {
        let checkpoints = [Sample.confirmed(.account(Sample.bank), rupees: 5_000), Sample.confirmed(.account(Sample.soloCard), rupees: 70_000)]
        var accounts = Sample.accounts
        accounts[0].isOffHome = true
        accounts[4].isOffHome = true
        let ledger = Ledger(accounts: accounts, groups: Sample.groups, entries: [], checkpoints: checkpoints)
        #expect(ledger.homeCards(.accounts).map(\.isOffHome) == [true, false])
        #expect(ledger.homeCards(.cards).map(\.isOffHome) == [true, false])
        #expect(ledger.homeTotals(on: Sample.today).inBank == Money(rupees: 5_000))
        #expect(ledger.homeTotals(on: Sample.today).cardDues == Money(rupees: 30_000))
    }

    /// A card added to the limit later shows up, so it isn't missed.
    @Test func aSharedLimitIsOffHomeWhenAllItsCardsAre() {
        #expect(ledger { for index in 5...8 { $0[index].isOffHome = true } }.homeCards(.cards).last?.isOffHome == true)
        #expect(ledger { for index in 5...7 { $0[index].isOffHome = true } }.homeCards(.cards).last?.isOffHome == false)
    }

    @Test func movingACardMovesOnlyItsPart() {
        let ledger = ledger()
        let order = ledger.accountOrder(putting: ledger.homeCards(.cards).reversed())
        #expect(order == [Sample.bank, Sample.savings, Sample.family, Sample.fund, Sample.cardA, Sample.cardB, Sample.cardC, Sample.cardD, Sample.soloCard])
        let banks = ledger.accountOrder(putting: ledger.homeCards(.accounts).reversed())
        #expect(banks.prefix(4) == [Sample.savings, Sample.bank, Sample.family, Sample.fund])
    }
}

@Suite struct LimitUsedTests {
    func percent(_ used: Int64, of limit: Int64) -> String? { CreditLine(id: .account(UUID()), limit: Money(rupees: limit), used: Money(rupees: used), emiToCome: .zero).percentUsed }

    @Test func isAWholePercentage() {
        #expect(percent(33_456, of: 100_000) == "33%")
        #expect(percent(33_500, of: 100_000) == "34%")
        #expect(percent(100_000, of: 100_000) == "100%")
        #expect(percent(125_000, of: 100_000) == "125%")
    }

    @Test func neverHidesALittleLeftOrALittleOver() {
        #expect(percent(300, of: 100_000) == "<1%")
        #expect(percent(99_800, of: 100_000) == ">99%")
        #expect(percent(100_200, of: 100_000) == ">100%")
    }

    @Test func nothingUsedOrPaidTooMuch() {
        #expect(percent(0, of: 100_000) == "0%")
        #expect(percent(-500, of: 100_000) == "0%")
        #expect(percent(500, of: 0) == nil)
    }
}

/// Where a card goes while it is dragged.
@Suite struct DropPlaceTests {
    /// Two columns of cards 100 wide, 10 apart, in rows of these heights.
    func grid(_ count: Int, heights: [CGFloat] = [150, 150, 150]) -> [CGRect] {
        (0..<count).map { index in
            CGRect(x: CGFloat(index % 2) * 110, y: heights[..<(index / 2)].reduce(0) { $0 + $1 + 10 }, width: 100, height: heights[index / 2])
        }
    }

    /// One below the other, 10 apart.
    func column(_ heights: [CGFloat]) -> [CGRect] {
        heights.indices.map { CGRect(x: 0, y: heights[..<$0].reduce(0) { $0 + $1 + 10 }, width: 210, height: heights[$0]) }
    }

    @Test func aGridCardTakesThePlaceUnderTheFinger() {
        #expect(DropPlace.index(of: 0, at: CGPoint(x: 150, y: 40), among: grid(4)) == 1)
        #expect(DropPlace.index(of: 0, at: CGPoint(x: 150, y: 200), among: grid(4)) == 3)
        #expect(DropPlace.index(of: 3, at: CGPoint(x: 20, y: 20), among: grid(4)) == 0)
    }

    @Test func aGridCardStaysBetweenPlaces() {
        #expect(DropPlace.index(of: 0, at: CGPoint(x: 105, y: 40), among: grid(4)) == 0)
        #expect(DropPlace.index(of: 2, at: CGPoint(x: 50, y: -90), among: grid(4)) == 2)
    }

    @Test func theEmptySpotAtTheEndIsTheLastPlace() {
        #expect(DropPlace.index(of: 0, at: CGPoint(x: 160, y: 200), among: grid(3)) == 2)
        #expect(DropPlace.index(of: 0, at: CGPoint(x: 160, y: 200), among: grid(1)) == 0)
    }

    @Test func inAColumnItPassesTheMiddle() {
        let frames = column([100, 300, 100])
        #expect(DropPlace.index(of: 0, at: CGPoint(x: 50, y: 200), among: frames) == 0)
        #expect(DropPlace.index(of: 0, at: CGPoint(x: 50, y: 270), among: frames) == 1)
        #expect(DropPlace.index(of: 0, at: CGPoint(x: 50, y: 900), among: frames) == 2)
        #expect(DropPlace.index(of: 2, at: CGPoint(x: 50, y: -40), among: frames) == 0)
    }

    /// Without this a small card over a tall one would jump back and forth.
    @Test func itStaysWhereItWasPut() {
        let finger = CGPoint(x: 50, y: 270)
        #expect(DropPlace.index(of: 0, at: finger, among: column([100, 300, 100])) == 1)
        #expect(DropPlace.index(of: 1, at: finger, among: column([300, 100, 100])) == 1)
    }

    @Test func nothingToMoveTo() {
        #expect(DropPlace.index(of: 0, at: .zero, among: []) == 0)
        #expect(DropPlace.index(of: 0, at: CGPoint(x: 5, y: 500), among: column([100])) == 0)
    }
}
