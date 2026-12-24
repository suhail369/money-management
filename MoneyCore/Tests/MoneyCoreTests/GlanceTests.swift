import Foundation
import Testing
@testable import MoneyCore

@Suite struct GlanceTests {
    let december = Month(2026, 12)
    let confirmed = [Sample.confirmed(.account(Sample.bank), rupees: 50_000), Sample.confirmed(.account(Sample.savings), rupees: 8_000),
                     Sample.confirmed(.account(Sample.soloCard), rupees: 70_000), Sample.confirmed(.limitGroup(Sample.shared), rupees: 180_000)]

    /// A widget that says something else than Home would make both of them useless.
    @Test func saysTheSameAsHome() {
        let plan = EMIPlan(cardID: Sample.soloCard, purchasePrice: Money(rupees: 6_000), instalmentAmount: Money(rupees: 1_000), count: 6,
                           firstDay: Day(2026, 12, 28), purchaseDay: Day(2026, 12, 24), createdAt: Sample.at(21))
        let ledger = Sample.ledger([Sample.spend(1_500), Sample.spend(2_000, from: Sample.soloCard)], confirmed, plans: [plan])
        let budgets = BudgetPlan([Budget(from: december, amount: Money(rupees: 40_000))])
        let glance = Glance(ledger: ledger, budgets: budgets, today: Sample.today)
        #expect(glance.day == Sample.today)
        #expect(glance.inBank == Money(rupees: 56_500))
        #expect(glance.cardDues == Money(rupees: 52_000))
        #expect(glance.accountsNotSet == 0 && glance.limitsNotSet == 0)
        #expect(glance.budget?.left == Money(rupees: 35_500))
        #expect(glance.budget == BudgetOverview(ledger: ledger, categories: CategoryTree(), plan: budgets, today: Sample.today).total)
    }

    @Test func countsWhatTheTotalsLeaveOut() {
        let glance = Glance(ledger: Sample.ledger([], [confirmed[0]]), budgets: BudgetPlan(), today: Sample.today)
        #expect(glance.inBank == Money(rupees: 50_000))
        #expect(glance.accountsNotSet == 1)
        #expect(glance.cardDues == .zero)
        #expect(glance.limitsNotSet == 2)
    }

    @Test func hasNoDuesWithoutACardAndNoBudgetWithoutOne() {
        let ledger = Ledger(accounts: [Sample.accounts[0]], checkpoints: [confirmed[0]])
        let glance = Glance(ledger: ledger, budgets: BudgetPlan(), today: Sample.today)
        #expect(glance.cardDues == nil)
        #expect(glance.budget == nil)
    }
}

@Suite struct GlanceFileTests {
    func withFolder(_ work: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try work(folder)
    }

    let glances = [Day(2026, 12, 31), Day(2027, 1, 1)].map {
        Glance(day: $0, inBank: Money(rupees: -20, paise: 5), cardDues: nil, accountsNotSet: 1, limitsNotSet: 0,
               budget: BudgetReport(budget: Money(rupees: 900), spent: Money(rupees: 850), stillDue: Money(rupees: 10), today: $0))
    }

    @Test func readsWhatWasWritten() throws {
        try withFolder { folder in
            let file = GlanceFile(folder: folder)
            #expect(file.read() == nil)
            try #expect(file.write(glances))
            #expect(GlanceFile(folder: folder).read() == glances)
        }
    }

    /// The iPhone only draws the widgets again a limited number of times a day.
    @Test func writingTheSameAgainIsNoChange() throws {
        try withFolder { folder in
            let file = GlanceFile(folder: folder)
            try file.write(glances)
            try #expect(!file.write(glances))
            try #expect(file.write([glances[1]]))
            #expect(file.read() == [glances[1]])
        }
    }

    @Test func aFileThatMakesNoSenseIsReplaced() throws {
        try withFolder { folder in
            let file = GlanceFile(folder: folder)
            try Data("[{}]".utf8).write(to: file.url)
            #expect(file.read() == nil)
            try #expect(file.write(glances))
            #expect(file.read() == glances)
        }
    }
}

@Suite struct GlanceTurnTests {
    let india = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        return calendar
    }()

    func glance(_ day: Day) -> Glance { Glance(day: day, inBank: Money(rupees: Int64(day.day)), cardDues: nil, accountsNotSet: 0, limitsNotSet: 0, budget: nil) }

    func turns(_ days: [Day], at now: Date, atMost: Int = 8) -> [Glance.Turn] { Glance.turns(of: days.map(glance), from: now, atMost: atMost, calendar: india) }

    @Test func eachDayStartsAtItsMidnight() {
        let days = [Day(2026, 12, 23), Day(2026, 12, 24), Day(2026, 12, 25)]
        let turns = turns(days, at: Sample.at(15))
        #expect(turns.map(\.glance) == days.map(glance) + [nil])
        #expect(turns.map(\.date) == [Sample.at(15), Sample.at(0, day: 24), Sample.at(0, day: 25), Sample.at(0, day: 26)])
    }

    @Test func leavesOutDaysThatHavePassed() {
        let turns = turns([Day(2026, 12, 21), Day(2026, 12, 22), Day(2026, 12, 23)], at: Sample.at(9))
        #expect(turns.map(\.glance) == [glance(Day(2026, 12, 23)), nil])
        #expect(turns.first?.date == Sample.at(9))
    }

    /// Old figures would look like today's, so it says that it doesn't know.
    @Test func knowsNothingAfterTheLastDay() {
        #expect(turns([Day(2026, 12, 21)], at: Sample.at(9)) == [Glance.Turn(date: Sample.at(9), glance: nil)])
        #expect(turns([], at: Sample.at(9)) == [Glance.Turn(date: Sample.at(9), glance: nil)])
    }

    /// After flying west it can be yesterday again.
    @Test func startsWithTheFirstDayWhenThatIsStillToCome() {
        let days = [Day(2026, 12, 24), Day(2026, 12, 25)]
        #expect(turns(days, at: Sample.at(22)).map(\.glance) == days.map(glance) + [nil])
        #expect(turns(days, at: Sample.at(22)).map(\.date) == [Sample.at(22), Sample.at(0, day: 25), Sample.at(0, day: 26)])
    }

    @Test func stopsAfterSoMany() {
        let days = (0..<31).map { Day(2026, 12, 23).adding(days: $0) }
        let turns = turns(days, at: Sample.at(9), atMost: 3)
        #expect(turns.map(\.glance) == days.prefix(3).map(glance))
    }
}

@Suite struct GlanceLinkTests {
    @Test func leadsBackToTheSamePage() {
        for link in GlanceLink.allCases { #expect(GlanceLink(link.url) == link) }
        #expect(GlanceLink(URL(string: "https://example.com/budget")!) == nil)
        #expect(GlanceLink(URL(string: "\(GlanceLink.scheme)://weather")!) == nil)
    }

    func glance(dues: Money?, budget: BudgetReport?) -> Glance { Glance(day: Sample.today, inBank: .zero, cardDues: dues, accountsNotSet: 0, limitsNotSet: 0, budget: budget) }

    @Test func figuresLeadToANewEntry() {
        let glance = glance(dues: .zero, budget: BudgetReport(budget: Money(rupees: 900), spent: Money(rupees: 950), today: Sample.today))
        #expect(glance.duesLink == .add)
        #expect(glance.budgetLink == .add)
    }

    /// A widget that asks for a budget has to lead to the budget.
    @Test func whatIsMissingLeadsToWhereItIsAdded() {
        let glance = glance(dues: nil, budget: nil)
        #expect(glance.duesLink == .bills)
        #expect(glance.budgetLink == .budget)
    }
}
