import MoneyCore
import MoneyStorage
import SwiftUI

/// When the iPhone reminds of card bills, subscriptions, loans and balances.
struct RemindersView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(ReminderPlanner.self) private var planner
    @Environment(\.openURL) private var openURL

    var body: some View {
        @Bindable var planner = planner
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if planner.isRefused, planner.settings.isOn { refusal }
                VStack(alignment: .leading, spacing: 8) {
                    VStack(spacing: 0) {
                        toggle("Card bills", isOn: turning(\.bills))
                        if planner.settings.bills {
                            DashedLine()
                            MenuRow(title: "Before the due day", options: [0, 1, 2, 3, 5, 7], selection: $planner.settings.daysBefore) { $0 == 0 ? "No" : $0 == 1 ? "1 day" : "\($0) days" }
                            DashedLine()
                            toggle("On the due day", isOn: $planner.settings.onDueDay)
                        }
                    }
                    .card(padding: 14)
                    note("Only for bills with something to pay. They stop when a bill is paid.")
                    if planner.settings.bills, !unknown.isEmpty {
                        Button { router.path.append(.billDays) } label: {
                            let text = unknown.count == 1 ? "\(unknown[0].name) has no due day yet" : "\(unknown.count) cards have no due day yet"
                            Text("\(text) \(Image(systemName: "chevron.right"))").accessibilityLabel(text).textStyle(.label).foregroundStyle(Color.warning)
                                .multilineTextAlignment(.leading).frame(minHeight: 44).contentShape(Rectangle()).padding(.horizontal, 14)
                        }
                        .buttonStyle(.plain)
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    VStack(spacing: 0) {
                        toggle("Subscriptions", isOn: turning(\.subscriptions))
                        DashedLine()
                        MenuRow(title: "Before it renews", options: [1, 2, 3, 5, 7, 10, 14], selection: $planner.settings.renewalDaysBefore) { $0 == 1 ? "1 day" : "\($0) days" }
                        if planner.settings.subscriptions, planner.settings.renewalDaysBefore > 1 {
                            DashedLine()
                            toggle("Also the day before", isOn: $planner.settings.dayBeforeRenewal)
                        }
                    }
                    .card(padding: 14)
                    note("The app also shows a subscription in red from that many days before.")
                }
                // Only for a loan with an EMI, otherwise there is nothing to remind of.
                if planner.settings.loans || !store.ledger.loans.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        toggle("Not enough for an EMI", isOn: turning(\.loans)).card(padding: 14)
                        note("3 days before a loan's EMI and the day before, only when the account that pays it won't have enough.")
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    VStack(spacing: 0) {
                        toggle("Check my balances", isOn: turning(\.balances))
                        if planner.settings.balances {
                            DashedLine()
                            MenuRow(title: "Day of the month", options: Array(1...28) + [31], selection: $planner.settings.balanceDay) { $0 == 31 ? "Last day" : $0.ordinal }
                        }
                    }
                    .card(padding: 14)
                    note("Once a month, to compare every account and card with your bank apps.")
                }
                if planner.settings.isOn {
                    VStack(alignment: .leading, spacing: 8) {
                        line("Time") { DatePicker("Time", selection: time, displayedComponents: .hourAndMinute).labelsHidden() }.card(padding: 14)
                        note("Reminders name the card, subscription or loan and the day, never an amount. Open the app now and then, because it plans about two months ahead.")
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Metrics.margin)
            .padding(.vertical, 14)
        }
        .scrollIndicators(.hidden)
        .background(Color.appBackground.ignoresSafeArea())
        .navigationTitle("Reminders")
        .navigationBarTitleDisplayMode(.inline)
        .task { await planner.checkPermission() }
    }

    private var unknown: [Account] { store.cardsInUse.filter { $0.billDays == nil } }

    private var refusal: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Notifications are off for MyMoney").textStyle(.row).foregroundStyle(Color.textPrimary)
            Text("No reminder will come until you turn them on in Settings, under Apps, MyMoney, Notifications.").textStyle(.label).foregroundStyle(Color.warning)
            Button("Open Settings") { if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) } }.buttonStyle(.pill(.secondary))
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.warningBackground, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
    }

    /// Turning one on is the moment to ask, because then it is clear what the notifications are for.
    private func turning(_ setting: WritableKeyPath<ReminderSettings, Bool>) -> Binding<Bool> {
        Binding { planner.settings[keyPath: setting] } set: { isOn in
            withAnimation(.snappy) { planner.settings[keyPath: setting] = isOn }
            if isOn { Task { await planner.askPermission() } }
        }
    }

    private var time: Binding<Date> {
        Binding { Calendar.current.date(bySettingHour: planner.settings.hour, minute: planner.settings.minute, second: 0, of: Date()) ?? Date() } set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            var settings = planner.settings
            (settings.hour, settings.minute) = (parts.hour ?? 9, parts.minute ?? 0)
            planner.settings = settings
        }
    }

    // MARK: Lines

    private func note(_ text: String) -> some View { Text(text).textStyle(.label).foregroundStyle(Color.textSecondary).padding(.horizontal, 14) }

    private func toggle(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) { Text(title).textStyle(.row).foregroundStyle(Color.textPrimary) }.tint(.accent).padding(.vertical, 4).frame(minHeight: 48)
    }

    private func line(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        HStack {
            Text(title).textStyle(.row).foregroundStyle(Color.textPrimary)
            Spacer(minLength: 8)
            content()
        }
        .frame(minHeight: 48)
    }
}

extension ReminderSettings {
    /// Such as `Card bills and balances`.
    var summary: String {
        let names = [bills ? "card bills" : nil, subscriptions ? "subscriptions" : nil, loans ? "loans" : nil, balances ? "balances" : nil].compactMap(\.self).formatted(.list(type: .and))
        return names.isEmpty ? "Off" : names.prefix(1).uppercased() + names.dropFirst()
    }
}
