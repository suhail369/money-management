import MoneyCore
import MoneyStorage
import SwiftUI

struct RootView: View {
    private enum Tab { case home, settings }

    @Environment(MoneyStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @State private var router = Router()
    @State private var tab = Tab.home
    @State private var choosesAdd = false

    var body: some View {
        @Bindable var router = router
        NavigationStack(path: $router.path) {
            Group {
                switch tab {
                case .home: HomeView()
                case .settings: SettingsView()
                }
            }
            .safeAreaInset(edge: .bottom) {
                BottomBar(items: [
                    .init(page: .home, symbol: "house.fill", title: "Home"),
                    .init(page: .settings, symbol: "gearshape.fill", title: "Settings"),
                ], selection: $tab, onAdd: add, onHoldAdd: add)
                .padding(.bottom, 4)
            }
            .toolbarVisibility(.hidden, for: .navigationBar)
            .background(Color.appBackground.ignoresSafeArea())
            .navigationDestination(for: Page.self, destination: page)
        }
        .tint(.accentText)
        .floatingSheet(isPresented: $choosesAdd) {
            AddChoices { choosesAdd = false; router.sheet = $0 }
        }
        .sheet(item: $router.sheet) { sheet in
            Group {
                switch sheet {
                case .account(let account): AccountForm(editing: account)
                case .limitGroup(let group): LimitGroupForm(group: group)
                case .confirm(let target): ConfirmView(target: target)
                case .payBill(let cardID): PayBillView(cardID: cardID)
                case .category(let category, let isNew): CategoryForm(category, isNew: isNew)
                }
            }
            .presentationCornerRadius(Metrics.sheetRadius)
            .presentationBackground(Color.appBackground)
        }
        .overlay(alignment: .top) {
            if let message = router.message {
                StatusPill(message: message.text, actionTitle: message.undo == nil ? nil : "Undo") {
                    message.undo?()
                    withAnimation(.snappy) { router.message = nil }
                }
                .padding(.top, 4)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .task(id: router.message?.id) {
            guard let message = router.message else { return }
            AccessibilityNotification.Announcement(message.text).post()
            guard (try? await Task.sleep(for: .seconds(message.undo == nil ? 2.5 : 6))) != nil else { return }
            withAnimation(.snappy) { router.message = nil }
        }
        .environment(router)
        .onChange(of: scenePhase) { if scenePhase == .active { store.refreshToday() } }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in store.refreshToday() }
    }

    /// A menu with one choice is only an extra tap.
    private func add() {
        if canPayBill { choosesAdd = true } else { router.sheet = .account(nil) }
    }

    private var canPayBill: Bool {
        let accounts = store.ledger.accounts.filter { !$0.isHidden }
        return accounts.contains { $0.group == .creditCard } && accounts.contains { $0.group.isSpendable }
    }

    @ViewBuilder private func page(_ page: Page) -> some View {
        switch page {
        case .account(let id): AccountPage(accountID: id)
        case .creditLine(let id): CreditLinePage(lineID: id)
        case .arrange: ArrangeAccountsView()
        case .categories: CategoriesView()
        case .category(let id): CategoryPage(categoryID: id)
        case .gallery: GalleryView()
        }
    }
}

private struct AddChoices: View {
    let onPick: (SheetPage) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Add").textStyle(.title).foregroundStyle(Color.textPrimary).padding(.bottom, 8)
            ChoiceRow(title: "Card bill payment", detail: "Money from your bank to a card", symbol: "arrow.left.arrow.right", color: .iconBlue) {
                onPick(.payBill(cardID: nil))
            }
            ChoiceRow(title: "Account or card", detail: "Bank, cash, credit card and more", symbol: "building.columns.fill", color: .iconViolet) {
                onPick(.account(nil))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
