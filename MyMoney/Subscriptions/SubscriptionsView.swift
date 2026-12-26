import MoneyCore
import MoneyStorage
import SwiftUI

/// Every subscription with its dates and prices. Those that renew soon are first, in red. The ones that are over are last.
struct SubscriptionsView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(ReminderPlanner.self) private var reminders

    var body: some View {
        let all = store.repeatsInOrder.filter { $0.subscription != nil }
        let soon = store.ledger.renewingSoon(within: reminders.settings.renewalDaysBefore, on: store.today)
        let others = all.filter { !soon.contains($0) }
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if all.isEmpty {
                    EmptyState(symbol: "play.square.stack", title: "No subscriptions yet", message: "Add each one once. See when it renews, what it costs then, and get a warning in time.",
                               buttonTitle: "Add a subscription", action: add)
                    if hasOtherRepeats { hint.frame(maxWidth: .infinity).multilineTextAlignment(.center) }
                } else {
                    totals
                    if !reminders.settings.subscriptions { offer }
                    if !soon.isEmpty { TitledSection(title: "Renews soon") { cards(soon, isSoon: true) } }
                    if !others.isEmpty { TitledSection(title: soon.isEmpty ? "All subscriptions" : "The others") { cards(others, isSoon: false) } }
                    if hasOtherRepeats { hint }
                }
                PastSubscriptionList()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Metrics.margin)
            .padding(.vertical, 14)
        }
        .scrollIndicators(.hidden)
        .background(Color.appBackground.ignoresSafeArea())
        .navigationTitle("Subscriptions")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if !all.isEmpty { Button("New", action: add) } }
    }

    private var totals: some View {
        let totals = store.ledger.subscriptionTotals
        return VStack(alignment: .leading, spacing: 2) {
            Text("Each month").textStyle(.body).foregroundStyle(Color.textSecondary)
            AmountText(amount: totals.perMonth.inWholeRupees, showsPaise: false)
            Text("\(totals.perYear.inWholeRupees.formatted()) a year").textStyle(.body).foregroundStyle(Color.textSecondary)
            if totals.perMonthLater > totals.perMonth {
                Text("\(totals.perMonthLater.inWholeRupees.formatted()) a month once the discounts end").textStyle(.body).foregroundStyle(Color.warning)
            }
            if totals.hasFamily { Text("Without those paid from family accounts").textStyle(.label).foregroundStyle(Color.textSecondary).padding(.top, 2) }
        }
    }

    /// The iPhone has to be allowed to notify, so this starts with a tap.
    private var offer: some View {
        Button {
            withAnimation(.snappy) { reminders.settings.subscriptions = true }
            Task {
                await reminders.askPermission()
                if reminders.isRefused { router.path.append(.reminders) } else { router.say("You'll get a reminder before each one renews") }
            }
        } label: {
            HStack(spacing: 12) {
                IconTile(symbol: "bell.fill", color: .iconOrange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Remind me before one renews").textStyle(.row).foregroundStyle(Color.textPrimary)
                    Text("A notification \(dayText) before\(reminders.settings.dayBeforeRenewal && reminders.settings.renewalDaysBefore > 1 ? ", and the day before" : "")")
                        .textStyle(.label).foregroundStyle(Color.textSecondary)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .card(dashed: true, padding: 14)
        }
        .buttonStyle(.plain)
    }

    private var dayText: String { reminders.settings.renewalDaysBefore == 1 ? "1 day" : "\(reminders.settings.renewalDaysBefore) days" }

    private func cards(_ rules: [RepeatRule], isSoon: Bool) -> some View {
        LazyVStack(spacing: 12) {
            ForEach(rules) { rule in
                Button { router.openedRepeat = rule } label: { SubscriptionCard(rule: rule, isSoon: isSoon) }
                    .buttonStyle(.plain)
                    .accessibilityHint("Shows more, to change or remove it")
            }
        }
    }

    private var hasOtherRepeats: Bool { store.ledger.repeats.contains { $0.subscription == nil && $0.entry.kind == .expense } }

    private var hint: some View {
        Button { router.path.append(.repeats) } label: {
            let text = "Does one already add itself as a repeating entry? Open it there and tap Make it a subscription."
            Text("\(text) \(Image(systemName: "chevron.right"))").accessibilityLabel(text).textStyle(.label).foregroundStyle(Color.textSecondary)
                .multilineTextAlignment(.leading).frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func add() {
        guard store.ledger.accounts.contains(where: { !$0.isHidden }) else { return router.sheet = .account(nil) }
        router.sheet = .subscription(store.ledger.newSubscription(on: store.today))
    }
}

/// Subscriptions and EMIs on Home, in one card. Red when something renews soon.
struct HomeRegular: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(ReminderPlanner.self) private var reminders

    var body: some View {
        let soon = store.ledger.renewingSoon(within: reminders.settings.renewalDaysBefore, on: store.today)
        let emis = store.ledger.emis(on: store.today)
        VStack(spacing: 0) {
            subscriptions(soon)
            if !store.cardsInUse.isEmpty || !emis.running.isEmpty {
                DashedLine()
                emi(emis)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .card(padding: 0)
    }

    private func subscriptions(_ soon: [RepeatRule]) -> some View {
        let totals = store.ledger.subscriptionTotals
        let next = store.repeatsInOrder.first { $0.subscription != nil && !store.ledger.isPaused($0) }
        let detail = switch soon.count {
        case 0: next.map { "Next is \(store.title(of: $0.entry)), \(store.text(ofComing: $0.next))" } ?? "See when each one renews"
        case 1: "\(store.title(of: soon[0].entry)) renews \(store.renewalWhen(of: soon[0]))"
        default: "\(soon.count) renew soon, \(store.title(of: soon[0].entry)) \(store.renewalWhen(of: soon[0]))"
        }
        return row("Subscriptions", detail, symbol: "play.square.stack.fill", color: .iconViolet, perMonth: totals.count > 0 ? totals.perMonth : nil, isRed: !soon.isEmpty) {
            router.path.append(.subscriptions)
        }
    }

    private func emi(_ emis: EMIList) -> some View {
        let next = emis.running.first.flatMap { plan in plan.instalments(after: store.today).first.map { "Next is \(store.title(of: plan)), \(store.text(ofComing: $0.day))" } }
        return row("EMIs", next ?? "Nothing to pay off", symbol: "calendar.badge.clock", color: .iconOrange, perMonth: emis.running.isEmpty ? nil : emis.perMonth, isRed: false) {
            router.path.append(.emis)
        }
    }

    private func row(_ title: String, _ detail: String, symbol: String, color: Color, perMonth: Money?, isRed: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                IconTile(symbol: symbol, color: color)
                // Very large text needs the whole width, so the amount goes below.
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 2) { words(title, detail, isRed: isRed); figure(perMonth, alignment: .leading) }
                    Spacer(minLength: 0)
                } else {
                    words(title, detail, isRed: isRed)
                    Spacer(minLength: 0)
                    figure(perMonth, alignment: .trailing)
                }
            }
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            .overlay(alignment: .leading) { if isRed { Capsule().fill(Color.dangerMark).frame(width: 4).padding(.vertical, 10).offset(x: -11) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private func words(_ title: String, _ detail: String, isRed: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).textStyle(.row).foregroundStyle(Color.textPrimary)
            Text(detail).textStyle(.label).fontWeight(isRed ? .medium : .regular).foregroundStyle(isRed ? Color.danger : .textSecondary)
        }
        .multilineTextAlignment(.leading)
    }

    @ViewBuilder private func figure(_ perMonth: Money?, alignment: HorizontalAlignment) -> some View {
        if let perMonth {
            VStack(alignment: alignment, spacing: 2) {
                Text(perMonth.inWholeRupees.formatted()).textStyle(.row).fontWeight(.semibold).foregroundStyle(Color.textPrimary)
                Text("a month").textStyle(.caption).foregroundStyle(Color.textSecondary)
            }
            .lineLimit(1)
            .fixedSize()
        } else {
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.textLargeMuted).accessibilityHidden(true)
        }
    }
}
