import Foundation
import MoneyCore

/// Everything that can change what is stored. A plain value, so it can be compared, logged and sent again.
/// `MoneyState.after(_:at:)` says what each one does.
public enum StoreEvent: Equatable, Sendable {
    // Accounts and cards
    /// `figure` is the balance the user typed, or the available limit of the card or its group.
    case accountSaved(Account, figure: Money?, limit: LimitChoice)
    case accountHidden(UUID, Bool)
    case accountsOffHome([UUID], Bool)
    case accountsReordered([UUID])
    case accountDeleted(UUID, AccountRemoval?)
    case limitShared(LimitGroup, cardIDs: Set<UUID>, available: Money?)
    /// Entries in `pending` aren't in the figure yet. For a loan around the end of a month, `hasInterest` says whether that month's interest is.
    case figureConfirmed(Checkpoint.Target, Money, pending: Set<ReviewItem.ID>, hasInterest: Bool? = nil)

    // Bills
    case billDaysSet(cardID: UUID, statement: Int, due: Int)
    case billDaysRemoved(cardID: UUID)
    case billAnswered(BillAnswer)
    case billAnswerRemoved(UUID)
    /// With a bill it also counts as all of that bill.
    case billPaid(LedgerEntry, closing: Bill?)

    // Loans
    /// The details of a loan account. The payment of its EMI gets the same amount.
    case loanSaved(Loan)
    /// Its account and payments stay.
    case loanRemoved(UUID)

    // Categories and budgets
    case categorySaved(MoneyCategory)
    case categoriesReordered([UUID])
    case categoryDeleted(UUID)
    /// Only does something while there are none.
    case categoriesStarted([MoneyCategory])
    case budgetsSet([UUID?: Money?])

    // Streaks
    case noSpendAnswered(Set<Day>, Bool)
    case rewardsSeen

    // Entries
    case entriesSaved([LedgerEntry])
    /// `instalments` are the ones to bring back as they were. The others are made from the plan.
    case planSaved(EMIPlan, instalments: [LedgerEntry])
    /// Also something bought on EMI, with its instalments.
    case entryDeleted(UUID, stopsRepeat: Bool)
    case photoRemoved(UUID, entryID: UUID)
    case entryRepeats(LedgerEntry, RepeatTerms)
    case repeatSaved(RepeatRule)
    case repeatStopped(UUID)
    /// Moves a subscription to the history. Saving its repeat brings it back from there.
    case subscriptionCancelled(UUID)
    case pastSubscriptionSaved(PastSubscription)
    case pastSubscriptionRemoved(UUID)
    case starSaved(Star)
    case starRemoved(UUID)

    // Everything at once
    case imported(ImportChanges)
    case importRemoved
    case restored(MoneyState)

    /// The app opened or midnight passed. What came due by itself is added after every event, so this one does nothing else.
    case dayCame
}

/// When an event happens, and the ID for the one new thing it may make. Events use nothing else from outside,
/// so the same events at the same moments always give the same state.
public struct Moment: Equatable, Sendable {
    let now: Date
    let today: Day
    let id: UUID
}

/// Takes a change back. It is made of events like any others, so it is checked when it runs, not when it was made.
public struct Undo: Equatable, Sendable {
    /// All of them are done together, or none.
    let events: [StoreEvent]
    /// Set when it only fits as long as nothing else was changed.
    var onlyAfter: Int?

    init(_ events: StoreEvent..., onlyAfter: Int? = nil) { self.init(events: events, onlyAfter: onlyAfter) }
    init(events: [StoreEvent], onlyAfter: Int? = nil) { (self.events, self.onlyAfter) = (events, onlyAfter) }
}
