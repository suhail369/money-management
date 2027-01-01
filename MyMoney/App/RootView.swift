import MoneyCore
import MoneyStorage
import SwiftUI

struct RootView: View {
    private enum Tab { case home, entries, stats, settings }

    @Environment(MoneyStore.self) private var store
    @Environment(Backups.self) private var backups
    @Environment(Locker.self) private var locker
    @Environment(ReminderPlanner.self) private var reminders
    @Environment(\.scenePhase) private var scenePhase
    @State private var router = Router()
    @State private var tab = Tab.home
    @State private var choosesAdd = false
    /// A widget was tapped while another form was open. The new entry comes after that form.
    @State private var addsNext = false
    @State private var celebrates: Int?
    /// The message a celebration covered, shown again afterwards so its Undo isn't lost.
    @State private var covered: Router.Message?
    /// Once each time the app is opened is enough.
    @State private var hasWarnedAboutBackup = false

    var body: some View {
        @Bindable var router = router
        NavigationStack(path: $router.path) {
            Group {
                switch tab {
                case .home: HomeView()
                case .entries: EntriesView(onAdd: add)
                case .stats: StatsView(onAdd: add)
                case .settings: SettingsView()
                }
            }
            .safeAreaInset(edge: .bottom) {
                Group {
                    if router.editsHome {
                        Button("Done") { withAnimation(.snappy) { router.editsHome = false } }.buttonStyle(.pill())
                            .shadow(color: Color.accent.opacity(0.3), radius: 12, y: 5)
                            .padding(.horizontal, Metrics.margin)
                    } else {
                        BottomBar(items: [
                            .init(page: .home, symbol: "house.fill", title: "Home"),
                            .init(page: .entries, symbol: "list.bullet", title: "Entries"),
                            .init(page: .stats, symbol: "chart.pie.fill", title: "Stats"),
                            .init(page: .settings, symbol: "gearshape.fill", title: "Settings"),
                        ], selection: $tab, onAdd: add, onHoldAdd: { choosesAdd = true })
                    }
                }
                .padding(.bottom, 4)
            }
            .toolbarVisibility(.hidden, for: .navigationBar)
            .background(Color.appBackground.ignoresSafeArea())
            .navigationDestination(for: Page.self, destination: page)
        }
        .tint(.accentText)
        .floatingSheet(isPresented: $choosesAdd) {
            AddChoices(day: router.dayToAddOn ?? store.today, canPayBill: canPayBill, canBuyOnEMI: hasCards, canAddEntry: hasAccounts) { choosesAdd = false; router.sheet = $0 }
        }
        .sensoryFeedback(.impact, trigger: choosesAdd) { _, isShown in isShown }
        .floatingSheet(isPresented: Binding { router.opened != nil } set: { if !$0 { router.opened = nil } }) {
            if let entry = router.opened { EntryDetail(entry: entry) }
        }
        .floatingSheet(isPresented: Binding { router.openedRepeat != nil } set: { if !$0 { router.openedRepeat = nil } }) {
            if let rule = router.openedRepeat { RepeatDetail(rule: rule) }
        }
        .floatingSheet(isPresented: Binding { router.openedPast != nil } set: { if !$0 { router.openedPast = nil } }) {
            if let past = router.openedPast { PastSubscriptionDetail(past: past) }
        }
        .floatingSheet(isPresented: Binding { router.found != nil } set: { if !$0 { router.found = nil } }) {
            if let found = router.found { RestoreSheet(restorer: found) }
        }
        .sheet(item: $router.sheet, onDismiss: { if addsNext, router.sheet == nil { addFromOutside() } }) { sheet in
            Group {
                switch sheet {
                case .account(let account): AccountForm(editing: account)
                case .addAccount(let group): AccountForm(adding: group)
                case .deleteAccount(let account): DeleteAccountView(account: account)
                case .shareLimit(let line): ShareLimitForm(from: line, in: store.ledger)
                case .confirm(let target, let shown): ConfirmView(target: target, shown: shown)
                case .payBill(let cardID, let isForBill): PayBillView(cardID: cardID, isForBill: isForBill)
                case .changeBill(let bill): ChangeBillForm(bill: bill)
                case .billDays(let cardID): BillDaysForm(card: store.ledger.account(cardID))
                case .category(let category, let isNew): CategoryForm(category, isNew: isNew)
                case .entry(let draft, let isNew): EntryForm(draft, isNew: isNew)
                case .repeatEntry(let entry): RepeatEntryForm(entry: entry)
                case .changeRepeat(let rule): EntryForm(changing: rule, in: store.ledger)
                case .subscription(let draft): SubscriptionForm(draft)
                case .pastSubscription(let past, let isNew): PastSubscriptionForm(past, isNew: isNew)
                case .loan(let draft): LoanForm(draft)
                case .changeLoan(let id, let rate): LoanChangeForm(loanID: id, rate: rate)
                case .loanPayment(let draft): LoanPaymentForm(draft)
                case .budget(let categoryID): BudgetForm(categoryID: categoryID, store: store)
                case .report(let period): ReportView(period: period)
                }
            }
            .appSheet()
        }
        .fullScreenCover(item: $router.photos) { PhotoViewer($0) }
        .showsMessages()
        .task(id: locker.lock.isLocked ? nil : router.message?.id) {
            // Behind the lock nobody sees it, so its time starts after unlocking.
            guard !locker.lock.isLocked, let message = router.message else { return }
            AccessibilityNotification.Announcement(message.text).post()
            guard (try? await Task.sleep(for: .seconds(message.undo == nil ? 2.5 : 6))) != nil else { return }
            withAnimation(.snappy) { router.message = nil }
        }
        .task(id: dueReward) {
            // Waits until a sheet that just closed is gone.
            guard let reward = dueReward, (try? await Task.sleep(for: .seconds(0.6))) != nil else { return }
            celebrate(reward)
        }
        .celebration($celebrates)
        .onChange(of: celebrates) {
            guard celebrates == nil, let message = covered else { return }
            covered = nil
            router.say(message.text, undo: message.undo)
        }
        .environment(router)
        .task { await backups.removeUnusedPhotos() }
        .onChange(of: scenePhase, initial: true) {
            switch scenePhase {
            case .active:
                backUpOnOpening()
                reminders.clearShown()
                reminders.plan(for: store)
                Task { await store.updateWidgets() }
            case .background: backUpBeforeLeaving()
            default: break
            }
        }
        .onChange(of: store.changes) {
            reminders.plan(for: store)
            Task { await store.updateWidgets() }
        }
        .onChange(of: store.justAdded, initial: true) { tellWhatWasAdded() }
        .onChange(of: reminders.settings) { reminders.plan(for: store) }
        .onChange(of: reminders.tapped, initial: true) { openTapped() }
        .onOpenURL { url in if let link = GlanceLink(url) { open(link) } }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in store.refreshToday() }
    }

    /// Goes to the page of a reminder.
    private func openTapped() {
        guard let page = reminders.tapped else { return }
        reminders.tapped = nil
        go(to: [page])
    }

    /// Goes where the widget that was tapped leads.
    private func open(_ link: GlanceLink) {
        switch link {
        case .add: addFromOutside()
        case .home:
            tab = .home
            go(to: [])
        case .bills: go(to: [.bills])
        case .budget: go(to: [.budget])
        }
    }

    /// From outside the app. A form that is open stays on top, so nothing typed is lost.
    private func go(to path: [Page]) {
        uncover()
        router.editsHome = false
        router.path = path
    }

    /// The same for a new entry, over the page that was open.
    private func addFromOutside() {
        uncover()
        addsNext = router.sheet?.isNewEntry == false
        guard router.sheet == nil else { return }
        // Otherwise the keyboard of the search page comes back under the form.
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        // The tap comes in before the app has looked whether midnight has passed.
        store.refreshToday()
        add(on: store.today)
    }

    /// Closes what is over the page and holds nothing typed.
    private func uncover() {
        (router.opened, router.openedRepeat, router.openedPast, router.found, choosesAdd) = (nil, nil, nil, nil, false)
        (router.photos, celebrates) = (nil, nil)
    }

    /// Says once what repeating entries added by themselves.
    private func tellWhatWasAdded() {
        guard let first = store.justAdded.first else { return }
        router.say(store.justAdded.count == 1 ? "\(store.title(of: EntryTemplate(first))) added" : "\(store.justAdded.count) repeating entries added")
        store.clearJustAdded()
    }

    private func backUpOnOpening() {
        store.refreshToday()
        Task {
            await backups.run()
            guard backups.problem != nil, !hasWarnedAboutBackup else { return }
            hasWarnedAboutBackup = true
            router.say("The daily backup didn't work. See Settings.", isProblem: true)
        }
    }

    /// Asks iOS for the time to finish, because it stops the app soon after it is left.
    private func backUpBeforeLeaving() {
        let time = ExtraTime()
        time.start()
        Task {
            await store.updateWidgets()
            await backups.run()
            time.end()
        }
    }

    private func add() { add(on: router.dayToAddOn ?? store.today) }

    /// Goes straight to an expense, the thing added most. Without an account there is nowhere to add it yet.
    private func add(on day: Day) {
        router.sheet = hasAccounts ? .entry(store.ledger.draft(.expense, on: day), isNew: true) : .account(nil)
    }

    /// A reward to celebrate, once nothing covers the screen.
    private var dueReward: Int? {
        router.sheet == nil && router.opened == nil && router.openedRepeat == nil && router.openedPast == nil && router.found == nil && !choosesAdd && !locker.lock.isLocked ? store.newReward : nil
    }

    /// A week, a month and a year fill the screen. The smaller rewards only get a message.
    private func celebrate(_ reward: Int) {
        router.attempt {
            try store.markRewardsSeen()
            if StreakReward.major.contains(reward) {
                (covered, router.message) = (router.message, nil)
                celebrates = reward
            } else {
                router.say("\(reward) no-spend days in a row!", undo: router.message?.undo)
            }
        }
    }

    private var hasAccounts: Bool { store.ledger.accounts.contains { !$0.isHidden } }

    private var hasCards: Bool { store.ledger.accounts.contains { $0.group == .creditCard && !$0.isHidden } }

    private var canPayBill: Bool { hasCards && store.ledger.accounts.contains { $0.group.isSpendable && !$0.isHidden } }

    @ViewBuilder private func page(_ page: Page) -> some View {
        switch page {
        case .account(let id): AccountPage(accountID: id)
        case .creditLine(let id): CreditLinePage(lineID: id)
        case .emi(let id): EMIPage(planID: id)
        case .arrange: ArrangeAccountsView()
        case .categories: CategoriesView()
        case .category(let id): CategoryPage(categoryID: id)
        case .budget: BudgetView()
        case .topic(let topic, let kind, let period): TopicPage(topic: topic, kind: kind, period: period)
        case .summary(let month): SummaryPage(month: month)
        case .streak: StreakView()
        case .streakSwitches: StreakSwitchesView()
        case .backup: BackupView()
        case .importing: ImportView(store: store)
        case .statement(let accountIDs): StatementView(accountIDs: accountIDs)
        case .balances: BalancesView()
        case .search(let accountIDs): SearchView(accountIDs: accountIDs)
        case .bills: BillsView()
        case .bill(let cardID): BillPage(cardID: cardID)
        case .billDays: BillDaysView()
        case .reminders: RemindersView()
        case .repeats: RepeatsView()
        case .subscriptions: SubscriptionsView()
        case .emis: EMIsView()
        case .loans: LoansView()
        case .loanCalculator(let id): LoanCalculator(loanID: id)
        case .loanYears(let id): LoanYears(loanID: id)
        case .loanHistory(let id): LoanHistoryView(loanID: id)
        case .lock: LockSettingsView()
        case .gallery: GalleryView()
        }
    }
}

@MainActor private final class ExtraTime {
    private var id = UIBackgroundTaskIdentifier.invalid

    func start() { id = UIApplication.shared.beginBackgroundTask { self.end() } }

    func end() {
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}

private struct AddChoices: View {
    @Environment(MoneyStore.self) private var store
    let day: Day
    let canPayBill: Bool
    let canBuyOnEMI: Bool
    let canAddEntry: Bool
    let onPick: (SheetPage) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Add").textStyle(.title).foregroundStyle(Color.textPrimary).padding(.bottom, 8)
            FittedScroll(limit: 520, shrinks: true) {
                VStack(spacing: 4) {
                    if canAddEntry {
                        ForEach(EntryKind.offered, id: \.self) { kind in
                            ChoiceRow(title: kind.title, detail: kind.detail, symbol: kind.symbol, color: kind.color) {
                                onPick(.entry(store.ledger.draft(kind, on: day), isNew: true))
                            }
                        }
                    }
                    if canBuyOnEMI {
                        ChoiceRow(title: "EMI purchase", detail: "Bought on a card, paid monthly", symbol: "calendar.badge.clock", color: .iconOrange) {
                            onPick(.entry(store.ledger.emiDraft(on: day), isNew: true))
                        }
                    }
                    if canAddEntry {
                        ChoiceRow(title: "Subscription", detail: "Shows when it renews, and warns you", symbol: "play.square.stack.fill", color: .iconViolet) {
                            onPick(.subscription(store.ledger.newSubscription(on: store.today)))
                        }
                    }
                    if canPayBill {
                        ChoiceRow(title: "Card bill payment", detail: "Money from your bank to a card", symbol: "creditcard.fill", color: .iconBlack) {
                            onPick(.payBill(cardID: nil))
                        }
                    }
                    ChoiceRow(title: "Account or card", detail: "Bank, cash, credit card and more", symbol: "building.columns.fill", color: .iconBlue) {
                        onPick(.account(nil))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
