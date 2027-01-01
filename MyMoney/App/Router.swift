import MoneyCore
import MoneyStorage
import Observation
import SwiftUI

enum Page: Hashable {
    case account(UUID)
    case creditLine(CreditLine.ID)
    case emi(UUID)
    case arrange
    case categories
    case category(UUID)
    case budget
    /// A category or note in Stats, starting at a period.
    case topic(Stats.Topic, CategoryKind, Period)
    /// What changed in a month, and where money could be saved.
    case summary(Month)
    case streak
    case streakSwitches
    case backup
    case importing
    /// Compares a statement with one of these accounts, or with any when empty.
    case statement(accountIDs: Set<UUID> = [])
    case balances
    /// Finds entries, with these accounts already chosen.
    case search(accountIDs: Set<UUID> = [])
    /// Every card bill.
    case bills
    /// The bill of one card.
    case bill(UUID)
    case billDays
    case reminders
    /// Every repeating entry.
    case repeats
    case subscriptions
    /// Everything bought on EMI.
    case emis
    /// Every loan.
    case loans
    /// What paying more, a closing date or another rate would do to a loan.
    case loanCalculator(UUID)
    /// Interest and loan paid off in each financial year.
    case loanYears(UUID)
    /// Every payment, interest and rate since its first day.
    case loanHistory(UUID)
    case lock
    case gallery
}

enum SheetPage: Identifiable, Hashable {
    case account(Account?)
    /// Starts with this kind chosen.
    case addAccount(AccountGroup)
    case deleteAccount(Account)
    /// Which cards have one limit. Starts with those on this limit ticked.
    case shareLimit(from: CreditLine.ID?)
    /// `shown` is the figure to start with, such as from a statement.
    case confirm(Checkpoint.Target, shown: Money? = nil)
    /// `isForBill` starts with what is left of the card's latest bill.
    case payBill(cardID: UUID?, isForBill: Bool = false)
    case changeBill(Bill)
    case billDays(cardID: UUID)
    case category(MoneyCategory, isNew: Bool)
    case entry(EntryDraft, isNew: Bool)
    /// Makes an entry that is there already repeat.
    case repeatEntry(LedgerEntry)
    case changeRepeat(RepeatRule)
    /// A new one, one to change, or a repeating entry to make one.
    case subscription(SubscriptionDraft)
    /// One that is over.
    case pastSubscription(PastSubscription, isNew: Bool)
    /// The rate, EMI and dates of a loan.
    case loan(LoanDraft)
    /// The bank changed the rate, the EMI or the tenure. Can start with a rate.
    case changeLoan(UUID, rate: Int? = nil)
    case loanPayment(LoanPaymentDraft)
    /// Nil for the monthly total.
    case budget(categoryID: UUID?)
    /// Nil starts with the last full month.
    case report(Period?)

    var id: Self { self }

    var isNewEntry: Bool { if case .entry(_, isNew: true) = self { true } else { false } }
}

/// Which page, sheet and message are showing.
@MainActor @Observable
final class Router {
    struct Message: Identifiable {
        let id = UUID()
        let text: String
        var isProblem = false
        var undo: (() -> Void)?
    }

    var path: [Page] = []
    var sheet: SheetPage?
    /// The entry whose details float over the screen.
    var opened: LedgerEntry?
    /// Its photos, filling the screen.
    var photos: ShownPhotos?
    /// The same for a repeating entry.
    var openedRepeat: RepeatRule?
    /// The same for a subscription that is over.
    var openedPast: PastSubscription?
    /// The backup file that was picked, shown over the screen.
    var found: Restorer? {
        // Closing it before anything was replaced stops the restore.
        didSet { if found !== oldValue { oldValue?.close() } }
    }
    var message: Message?
    /// Home's cards are being moved and hidden.
    var editsHome = false
    /// The day chosen on the calendar, where + then adds. Nil for today.
    var dayToAddOn: Day?

    func say(_ text: String, isProblem: Bool = false, undo: (() -> Void)? = nil) {
        withAnimation(.snappy) { message = Message(text: text, isProblem: isProblem, undo: undo) }
    }

    /// The page of a card moves along when the card starts or stops sharing its limit.
    func follow(_ ledger: Ledger) {
        path = path.compactMap { page in
            guard case .creditLine(let id) = page else { return page }
            return ledger.lineNow(id).map { .creditLine($0) }
        }
    }

    /// Runs a change that has no form to show a problem in, and says what went wrong.
    func attempt(_ work: () throws -> Void) {
        do { try work() } catch { say(error.localizedDescription, isProblem: true) }
    }
}

extension View {
    func appSheet() -> some View {
        presentationCornerRadius(Metrics.sheetRadius).presentationBackground(Color.appBackground)
    }

    /// Shows the router's message on top, also inside a sheet that stays open after saving.
    func showsMessages() -> some View { modifier(Messages()) }
}

private struct Messages: ViewModifier {
    @Environment(Router.self) private var router

    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            if let message = router.message {
                StatusPill(message: message.text, isProblem: message.isProblem, actionTitle: message.undo == nil ? nil : "Undo") {
                    // Goes first, so that Undo can say what went wrong.
                    withAnimation(.snappy) { router.message = nil }
                    message.undo?()
                }
                .padding(.top, 4)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
    }
}
