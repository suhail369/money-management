import Foundation

/// A subscription that is over. It is only there to look back at: it adds nothing, warns about nothing and counts in no total.
/// Much of one from years ago is forgotten, so little of it is needed.
public struct PastSubscription: Identifiable, Hashable, Sendable {
    /// That of the subscription it was. One is either running or past.
    public var id: UUID
    public var name: String
    public var since: Day
    /// The day the user cancelled it.
    public var cancelled: Day?
    /// The day the next payment would have been.
    public var paidUntil: Day?
    /// What a payment cost at the end. Zero while it was free.
    public var price: Money
    /// What the next one would have cost. Nil for the same, or when it isn't known.
    public var renewalPrice: Money?
    /// Nil for one that was paid once.
    public var frequency: Frequency?
    public var email: String
    public var notes: String
    public var accountID: UUID?
    public var categoryID: UUID?

    public init(id: UUID = UUID(), name: String, since: Day, cancelled: Day? = nil, paidUntil: Day? = nil, price: Money, renewalPrice: Money? = nil, frequency: Frequency? = nil,
                email: String = "", notes: String = "", accountID: UUID? = nil, categoryID: UUID? = nil) {
        (self.id, self.name, self.since, self.cancelled, self.paidUntil) = (id, name, since, cancelled, paidUntil)
        (self.price, self.renewalPrice, self.frequency) = (price, renewalPrice, frequency)
        (self.email, self.notes, self.accountID, self.categoryID) = (email, notes, accountID, categoryID)
    }

    /// The day it ended, as far as it is known.
    public var ended: Day? { cancelled ?? paidUntil }

    /// As it is saved. Says what is wrong with it.
    public func checked() throws -> PastSubscription {
        var past = self
        past.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        (past.email, past.notes) = (email.trimmingCharacters(in: .whitespacesAndNewlines), notes.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !past.name.isEmpty else { throw SubscriptionProblem.nameMissing }
        guard [cancelled, paidUntil].allSatisfy({ $0.map { $0 >= since } ?? true }) else { throw SubscriptionProblem.endedBeforeItStarted }
        return past
    }
}

extension [PastSubscription] {
    public var lastEndedFirst: [PastSubscription] { sorted { ($0.ended ?? $0.since, $0.since, $0.id) > ($1.ended ?? $1.since, $1.since, $1.id) } }
}

extension RepeatRule {
    /// What is left of it in the history, once the user has cancelled it. Nil for an ordinary repeating entry.
    public func cancelled(on day: Day) -> PastSubscription? {
        guard let subscription else { return nil }
        return PastSubscription(id: id, name: entry.note, since: subscription.since, cancelled: max(day, subscription.since), paidUntil: max(next, subscription.since),
                                price: currentAmount, renewalPrice: renewalAmount == currentAmount ? nil : renewalAmount, frequency: frequency, email: subscription.email,
                                notes: subscription.notes, accountID: entry.accountID, categoryID: entry.categoryID)
    }
}

extension Ledger {
    /// The same one signed up for again. The old one stays in the history.
    public func newSubscription(again past: PastSubscription, on day: Day, id: UUID = UUID()) -> SubscriptionDraft {
        var draft = newSubscription(on: day, id: id)
        let price = past.renewalPrice ?? past.price
        (draft.name, draft.price, draft.frequency) = (past.name, price > .zero ? price : nil, past.frequency ?? .monthly)
        (draft.categoryID, draft.email, draft.notes) = (past.categoryID, past.email, past.notes)
        if let account = account(past.accountID), !account.isHidden { draft.accountID = account.id }
        return draft
    }
}
