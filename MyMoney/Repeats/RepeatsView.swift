import MoneyCore
import MoneyStorage
import SwiftUI

extension Frequency {
    /// Its title inside a sentence. `Monday to Friday` keeps its capital.
    var titleInside: String { self == .weekdays || self == .weekends ? title : title.prefix(1).lowercased() + title.dropFirst() }
}

extension MoneyStore {
    /// Its note, or else its category or kind.
    func title(of entry: EntryTemplate) -> String { entry.note.isEmpty ? entry.categoryID.flatMap { categories[$0]?.name } ?? entry.kind.title : entry.note }

    /// Such as `Main Bank`, or `Main Bank to Savings`.
    func accountNames(of entry: EntryTemplate) -> String {
        [entry.accountID, entry.toAccountID].compactMap { ledger.account($0)?.name }.joined(separator: " to ")
    }

    func icon(of entry: EntryTemplate) -> EntryRow.Icon {
        entry.categoryID.flatMap { categories[$0] }.map { .emoji(categories.icon(for: $0)) } ?? .symbol(entry.kind.symbol, entry.kind.color)
    }

    /// Such as `Every month, next Sat, 23 Jan`. One that ends also has its last day.
    func text(of rule: RepeatRule) -> String {
        "\(rule.frequency.title)\(ending(of: rule)), \(ledger.isPaused(rule) ? "paused" : "next \(rule.next.title(today: today))")"
    }

    /// The same with the day first, for a row that cuts off its end. Such as `Next Sat 26 Dec, every month`.
    func shortText(of rule: RepeatRule) -> String {
        let next = rule.next.year == today.year ? rule.next.nearTitle : rule.next.title(today: today)
        return "\(ledger.isPaused(rule) ? "Paused" : "Next \(next)"), \(rule.frequency.titleInside)\(ending(of: rule))"
    }

    /// Such as ` until 25 Dec`, or nothing for one that goes on.
    func ending(of rule: RepeatRule) -> String {
        rule.last.map { " until \($0.year == today.year ? $0.shortDate : $0.title(today: today))" } ?? ""
    }

    /// Why nothing is added now.
    func pauseText(of rule: RepeatRule) -> String? {
        guard let account = ledger.accounts.first(where: { $0.isHidden && rule.entry.uses($0.id) }) else { return nil }
        return "Nothing is added while \(account.name) is hidden."
    }

    /// The one that comes next is first. Paused ones are last.
    var repeatsInOrder: [RepeatRule] {
        let (paused, running) = (ledger.repeats.filter(ledger.isPaused), ledger.repeats.filter { !ledger.isPaused($0) })
        return running.sorted { ($0.next, $0.createdAt) < ($1.next, $1.createdAt) } + paused
    }
}

/// Every entry that adds itself, with the day of the next one.
struct RepeatsView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        let rules = store.repeatsInOrder, coming = store.ledger.stillToCome(after: store.today)
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if rules.isEmpty {
                    EmptyState(symbol: "repeat", title: "Nothing repeats yet", message: "Rent, a salary or a subscription can add itself on its day.", buttonTitle: "Add one", action: add)
                } else {
                    if coming.count > 0 {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Still to come this month").textStyle(.body).foregroundStyle(Color.textSecondary)
                            AmountText(amount: coming.spent)
                            if coming.received > .zero { Text("+\(coming.received.formatted()) coming in").textStyle(.label).foregroundStyle(Color.income) }
                        }
                    }
                    LazyVStack(spacing: 0) {
                        ForEach(rules) { rule in
                            Button { router.openedRepeat = rule } label: {
                                EntryRow(icon: store.icon(of: rule.entry), title: store.title(of: rule.entry), subtitle: store.shortText(of: rule), amount: rule.nextAmount, kind: rule.entry.kind,
                                         subtitleLines: rule.last == nil ? 1 : 2)
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Shows the details")
                        }
                    }
                }
                Text("To repeat an entry you already have, open it and tap Repeat.").textStyle(.label).foregroundStyle(Color.textSecondary)
                    .frame(maxWidth: .infinity, alignment: rules.isEmpty ? .center : .leading).multilineTextAlignment(rules.isEmpty ? .center : .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Metrics.margin)
            .padding(.vertical, 14)
        }
        .scrollIndicators(.hidden)
        .background(Color.appBackground.ignoresSafeArea())
        .navigationTitle("Repeating entries")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if !rules.isEmpty { Button("New", action: add) } }
    }

    private func add() {
        guard store.ledger.accounts.contains(where: { !$0.isHidden }) else { return router.sheet = .account(nil) }
        var draft = store.ledger.draft(.expense, on: store.today)
        draft.repeats = RepeatTerms()
        router.sheet = .entry(draft, isNew: true)
    }
}

/// Everything about one repeating entry, floating over the screen.
struct RepeatDetail: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(ReminderPlanner.self) private var reminders
    let rule: RepeatRule

    var body: some View {
        let entry = rule.entry, isSubscription = rule.subscription != nil
        VStack(alignment: .leading, spacing: 14) {
            Text(store.title(of: entry)).textStyle(.title).foregroundStyle(Color.textPrimary).padding(.trailing, 40).accessibilityAddTraits(.isHeader)
            PriceText(price: rule.currentAmount)
            if !store.ledger.renewingSoon(within: reminders.settings.renewalDaysBefore, on: store.today).filter({ $0.id == rule.id }).isEmpty { RenewalAlert(rule: rule) }
            VStack(spacing: 8) {
                DetailLine(title: "Repeats", value: rule.frequency.title)
                if isSubscription {
                    ForEach(store.subscriptionFacts(of: rule), id: \.title) { DetailLine(title: $0.title, value: $0.value) }
                } else {
                    DetailLine(title: "Next one", value: store.ledger.isPaused(rule) ? "Paused" : rule.next.title(today: store.today))
                }
                if let last = rule.last, let left = rule.left {
                    DetailLine(title: "Last one", value: last.title(today: store.today))
                    DetailLine(title: "Left", value: "\(left), \(Money(paise: rule.entry.amount.paise * Int64(left)).formatted()) in all")
                }
                EntryFacts(entry: entry, showsKind: !isSubscription)
                if let email = rule.subscription?.email, !email.isEmpty { DetailLine(title: "Email", value: email) }
            }
            if let paused = store.pauseText(of: rule) { Text(paused).textStyle(.label).foregroundStyle(Color.warning) }
            if !entry.details.isEmpty { Text(entry.details).textStyle(.body).foregroundStyle(Color.textPrimary) }
            if let notes = rule.subscription?.notes, !notes.isEmpty { Text(notes).textStyle(.body).foregroundStyle(Color.textPrimary) }
            if isSubscription { Text("Cancel it with the seller first. Here it moves to your past subscriptions.").textStyle(.label).foregroundStyle(Color.textSecondary) }
            VStack(spacing: 10) {
                if !isSubscription, entry.kind == .expense, !entry.paysLoan { Button("Make it a subscription", action: change).buttonStyle(.pill(.secondary)) }
                HStack(spacing: 10) {
                    Button(isSubscription ? "I cancelled it" : "Stop repeating", action: stop).buttonStyle(.pill(.blocked))
                    Button("Edit") { if isSubscription { change() } else { (router.openedRepeat, router.sheet) = (nil, entry.paysLoan ? .loanPayment(LoanPaymentDraft(rule)) : .changeRepeat(rule)) } }.buttonStyle(.pill())
                }
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Opens the form of a subscription.
    private func change() { (router.openedRepeat, router.sheet) = (nil, .subscription(store.ledger.draft(subscription: rule))) }

    private func stop() {
        router.openedRepeat = nil
        router.attempt {
            let undo = store.undo(ofRepeat: rule.id)
            let isSubscription = rule.subscription != nil
            if isSubscription { try store.cancelSubscription(rule.id) } else { try store.stopRepeat(rule.id) }
            router.say(isSubscription ? "Moved to past subscriptions" : "Stopped. Earlier ones stay.") { router.attempt { try store.send(undo) } }
        }
    }
}

/// Kind, category, accounts and fee, in a floating sheet.
struct EntryFacts: View {
    @Environment(MoneyStore.self) private var store
    let entry: EntryTemplate
    var showsKind = true

    var body: some View {
        let category = entry.categoryID.flatMap { store.categories[$0] }
        if showsKind { DetailLine(title: "Kind", value: entry.kind.title) }
        if entry.kind != .transfer { DetailLine(title: "Category", value: category.map { "\(store.categories.icon(for: $0)) \(store.categories.fullName(of: $0))" } ?? "None") }
        DetailLine(title: entry.kind == .transfer ? "Accounts" : "Account", value: store.accountNames(of: entry))
        if entry.fee > .zero { DetailLine(title: "Fee", value: entry.fee.formatted()) }
    }
}

/// What repeating entries still add this month, above the days of Entries.
struct ComingLine: View {
    @Environment(Router.self) private var router
    let coming: StillToCome

    var body: some View {
        Button { router.path.append(.repeats) } label: {
            HStack(spacing: 10) {
                Image(systemName: "repeat").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.accentText).accessibilityHidden(true)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { title; Spacer(minLength: 8); amounts }
                    VStack(alignment: .leading, spacing: 2) { title; amounts }.frame(maxWidth: .infinity, alignment: .leading)
                }
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.textLargeMuted).accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spoken)
        .accessibilityHint("Shows the repeating entries")
    }

    private var spoken: String {
        ["Still to come this month: \(coming.count)", coming.received > .zero ? "\(coming.received.formatted()) coming in" : nil,
         coming.spent > .zero ? "\(coming.spent.formatted()) to spend" : nil].compactMap(\.self).joined(separator: ", ")
    }

    private var title: some View {
        Text("Still to come this month: \(coming.count)").textStyle(.label).foregroundStyle(Color.textPrimary).multilineTextAlignment(.leading)
    }

    private var amounts: some View {
        HStack(spacing: 8) {
            if coming.received > .zero { Text("+\(coming.received.formatted())").foregroundStyle(Color.income) }
            if coming.spent > .zero { Text(coming.spent.formatted()).foregroundStyle(Color.textPrimary) }
        }
        .textStyle(.label).fontWeight(.semibold).lineLimit(1)
    }
}
