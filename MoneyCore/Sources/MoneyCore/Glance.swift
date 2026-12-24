import Foundation

/// What the widgets show on one day: the totals of Home, and this month's budget.
/// The app works it out, because a widget can't open the app's database.
public struct Glance: Hashable, Codable, Sendable {
    public let day: Day
    public let inBank: Money
    /// Nil without a credit card.
    public let cardDues: Money?
    /// How many accounts and limits the totals leave out, because the user hasn't set them yet.
    public let accountsNotSet: Int
    public let limitsNotSet: Int
    /// Nil without a monthly budget.
    public let budget: BudgetReport?

    public init(day: Day, inBank: Money, cardDues: Money?, accountsNotSet: Int, limitsNotSet: Int, budget: BudgetReport?) {
        (self.day, self.inBank, self.cardDues, self.budget) = (day, inBank, cardDues, budget)
        (self.accountsNotSet, self.limitsNotSet) = (accountsNotSet, limitsNotSet)
    }

    public init(ledger: Ledger, budgets: BudgetPlan, today: Day) {
        let totals = ledger.homeTotals(on: today)
        self.init(day: today, inBank: totals.inBank, cardDues: ledger.creditLineIDs.isEmpty ? nil : totals.cardDues,
                  accountsNotSet: totals.unconfirmedAccounts.count, limitsNotSet: totals.unconfirmedLines.count,
                  budget: budgets.report(spent: ledger.spending(in: today.inMonth).total, in: ledger, today: today))
    }
}

extension Glance {
    /// Without a card, the card dues ask for one.
    public var duesLink: GlanceLink { cardDues == nil ? .bills : .add }

    /// Without a budget, its widget asks to set one.
    public var budgetLink: GlanceLink { budget == nil ? .budget : .add }
}

extension Glance {
    /// From `date` on a widget shows `glance`. Nil when it doesn't know any more, until the app is opened.
    public struct Turn: Hashable, Sendable {
        public let date: Date
        public let glance: Glance?

        public init(date: Date, glance: Glance?) { (self.date, self.glance) = (date, glance) }
    }

    /// What a widget shows from now on. Each day starts at its midnight, and days that have passed are left out.
    public static func turns(of glances: [Glance], from now: Date, atMost count: Int, calendar: Calendar = .current) -> [Turn] {
        func start(of day: Day) -> Date { calendar.startOfDay(for: day.date(calendar: calendar)) }
        let today = Day(now, calendar: calendar), coming = glances.filter { $0.day >= today }
        guard let last = coming.last else { return [Turn(date: now, glance: nil)] }
        let turns = coming.enumerated().map { Turn(date: $0 == 0 ? now : start(of: $1.day), glance: $1) }
        return Array((turns + [Turn(date: start(of: last.day.adding(days: 1)), glance: nil)]).prefix(count))
    }
}

/// The small file the app leaves for its widgets. It holds only what they show.
public struct GlanceFile: Sendable {
    let url: URL

    public init(folder: URL) { url = folder.appending(path: "glances.json") }

    /// In the folder the app and its widgets share. Nil when the app was signed without one. The name is also in both entitlements files.
    public static let shared = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.app.mymoney.MyMoney").map(GlanceFile.init)

    /// Nil when there is none, or when it makes no sense.
    public func read() -> [Glance]? { (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode([Glance].self, from: $0) } }

    /// False when the file said exactly this already, so the widgets don't have to be drawn again.
    @discardableResult
    public func write(_ glances: [Glance]) throws -> Bool {
        guard read() != glances else { return false }
        try JSONEncoder().encode(glances).write(to: url, options: .atomic)
        return true
    }
}

/// Where a tap on a widget leads: to a new entry, or to what the widget asks for while it has no figures.
public enum GlanceLink: String, CaseIterable, Sendable {
    case add, home, bills, budget

    /// Not registered with the iPhone, so other apps can't use it.
    static let scheme = "mymoney-widget"

    public var url: URL { URL(string: "\(Self.scheme)://\(rawValue)")! }

    public init?(_ url: URL) {
        guard url.scheme == Self.scheme, let link = url.host().flatMap(Self.init) else { return nil }
        self = link
    }
}
