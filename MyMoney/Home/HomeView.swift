import MoneyCore
import MoneyStorage
import SwiftUI

struct HomeView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    @AppStorage("homeLayout") private var layout = HomeLayout()
    @AppStorage("hidesBillTip") private var hidesBillTip = false
    @State private var drag = HomeDrag()
    @State private var position = ScrollPosition(edge: .top)

    private var isEditing: Bool { router.editsHome }

    var body: some View {
        if store.ledger.accounts.allSatisfy(\.isHidden) {
            VStack(spacing: 4) {
                EmptyState(symbol: "building.columns", title: "Add your first account",
                           message: "Start with the bank account you use most, then add your cards.",
                           buttonTitle: "Add an account") { router.sheet = .account(nil) }
                if store.isEmpty {
                    Button("Import from Money Manager") { router.path.append(.importing) }
                        .textStyle(.row).foregroundStyle(Color.accentText).frame(minHeight: 44)
                    Button("Restore a backup") { router.path.append(.backup) }
                        .textStyle(.row).foregroundStyle(Color.accentText).frame(minHeight: 44)
                }
            }
            .padding(Metrics.margin)
            .frame(maxHeight: .infinity)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    if isEditing { editingHint } else { totals; NewSummary() }
                    ForEach(shownParts, id: \.self) { part($0) }
                }
                .padding(.horizontal, Metrics.margin)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .coordinateSpace(.named(HomeDrag.space))
                .overlay { floating }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { drag.pageMoved(to: $0) }
                .contentShape(Rectangle())
                .gesture(HoldAndDrag(delay: isEditing ? 0.15 : 0.4, canStart: { item(at: $0) != nil }, action: dragged))
                .animation(.snappy, value: drag.cards)
                .animation(.snappy, value: drag.parts)
            }
            .scrollIndicators(.hidden)
            .scrollPosition($position)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { drag.window = $0 }
            .task(id: drag.scrollStep) {
                while drag.scrollStep != 0, let next = drag.nextOffset, !Task.isCancelled {
                    position.scrollTo(y: next)
                    try? await Task.sleep(for: .milliseconds(16))
                }
            }
            .sensoryFeedback(.impact, trigger: drag.isDragging) { _, isDragging in isDragging }
            .sensoryFeedback(.selection, trigger: drag.cards)
            .sensoryFeedback(.selection, trigger: drag.parts)
        }
    }

    // MARK: Top

    private var totals: some View {
        let totals = store.ledger.homeTotals(on: store.today)
        let missing = totals.unconfirmedAccounts.count + totals.unconfirmedLines.count
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text("In bank").textStyle(.body).foregroundStyle(Color.textSecondary)
                Spacer(minLength: 8)
                editButton
                StreakChip(report: store.streak) { router.path.append(.streak) }
            }
            AmountText(amount: totals.inBank)
            if !store.ledger.creditLineIDs.isEmpty {
                Text("Card dues \(Text(totals.cardDues.formatted()).foregroundStyle(Color.textPrimary))")
                    .textStyle(.body).foregroundStyle(Color.textSecondary)
            }
            if missing > 0 {
                Button { router.path.append(.balances) } label: {
                    let text = "Doesn't include \(missing) \(missing == 1 ? "account" : "accounts") you haven't set yet"
                    Text("\(text) \(Image(systemName: "chevron.right"))").accessibilityLabel(text)
                        .textStyle(.label).foregroundStyle(Color.warning).multilineTextAlignment(.leading).frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var editButton: some View {
        Button { withAnimation(.snappy) { router.editsHome = true } } label: {
            Text("Edit").textStyle(.row).fontWeight(.semibold).foregroundStyle(Color.accentText).fixedSize()
                .padding(.horizontal, 15).padding(.vertical, 6).frame(minHeight: 44)
                .background(Color.card, in: Capsule()).overlay(Capsule().strokeBorder(Color.cardBorder)).contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Edit Home")
        .accessibilityHint("Moves and hides cards")
    }

    private var editingHint: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Edit Home").textStyle(.number).foregroundStyle(Color.textPrimary).accessibilityAddTraits(.isHeader)
            Text("Hold a card, then drag it to a new place. Tap an eye to hide a card. Cards you hide here still count in your totals.")
                .textStyle(.body).foregroundStyle(Color.textSecondary)
        }
        .padding(.top, 8)
    }

    // MARK: Parts

    /// Those with something to show. While editing also what is hidden, so it can be brought back.
    private var shownParts: [HomeLayout.Part] {
        if case .part = drag.lifted?.item { return drag.parts }
        return layout.parts.filter { part in
            switch part {
            case .bills: isEditing ? !store.cardsInUse.isEmpty : !layout.offHome.contains(part) && DueSoon.hasSomething(in: store, hidesTip: hidesBillTip)
            case .budget, .regular: isEditing || !layout.offHome.contains(part)
            default: !cards(in: part).isEmpty
            }
        }
    }

    private func cards(in part: HomeLayout.Part) -> [HomeCard] {
        let cards = store.ledger.homeCards(part)
        if case .card(let id) = drag.lifted?.item, cards.contains(where: { $0.id == id }) { return drag.cards }
        return cards.filter { isEditing || !$0.isOffHome }
    }

    @ViewBuilder private func part(_ part: HomeLayout.Part) -> some View {
        let item = HomeDrag.Item.part(part), isLifted = drag.lifted?.item == item
        if item.isSection {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(part.title).textStyle(.title).foregroundStyle(Color.textPrimary).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    if isEditing { handle } else if part == .loans { addButton("loan") { router.sheet = .loan(store.loanForm()) } } else if let group = part.groupToAdd {
                        addButton(group == .creditCard ? "card" : "account") { router.sheet = .addAccount(group) }
                    }
                }
                .modifier(MoveActions(isOn: isEditing, up: move(part, by: -1), down: move(part, by: 1)))
                let cards = ForEach(cards(in: part)) { card($0, in: part) }
                // A loan has more to say, so it takes the whole width.
                if part == .loans { VStack(spacing: Metrics.cardGap) { cards } } else { CardGrid { cards } }
            }
            .opacity(isLifted ? 0.35 : 1)
            .place(of: item, in: drag)
        } else {
            look(of: part)
                .allowsHitTesting(!isEditing)
                .accessibilityElement(children: isEditing ? .ignore : .contain)
                .accessibilityLabel(isEditing ? part.title : "")
                .modifier(MoveActions(isOn: isEditing, up: move(part, by: -1), down: move(part, by: 1)))
                .modifier(EyeButton(name: part.title, isOn: isEditing, isOffHome: layout.offHome.contains(part)) { layout.toggle(part) })
                .opacity(isLifted ? 0 : 1)
                .place(of: item, in: drag)
        }
    }

    /// The parts that are one card each.
    @ViewBuilder private func look(of part: HomeLayout.Part) -> some View {
        if part == .budget { HomeBudget() } else if part == .regular { HomeRegular() } else if isEditing { BillsPlace() } else { DueSoon() }
    }

    private func addButton(_ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label("Add", systemImage: "plus").labelStyle(.titleAndIcon).textStyle(.row).fontWeight(.semibold).foregroundStyle(Color.accentText)
                .padding(.leading, 12).frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Easy to tap, without pushing the cards down.
        .padding(.vertical, -12)
        .accessibilityLabel("Add \(name)")
    }

    private var handle: some View {
        Image(systemName: "line.3.horizontal").font(.system(size: 17, weight: .medium)).foregroundStyle(Color.textSecondary)
            .frame(width: 30, height: 24).accessibilityHidden(true)
    }

    // MARK: Cards

    private func card(_ card: HomeCard, in part: HomeLayout.Part) -> some View {
        Button { open(card) } label: { look(of: card) }
            .buttonStyle(.plain)
            .allowsHitTesting(!isEditing)
            .accessibilityRemoveTraits(isEditing ? .isButton : [])
            .modifier(MoveActions(isOn: isEditing, up: move(card, in: part, by: -1), down: move(card, in: part, by: 1)))
            .modifier(EyeButton(name: name(of: card), isOn: isEditing, isOffHome: card.isOffHome) {
                router.attempt { try store.setOffHome(!card.isOffHome, accountIDs: card.accountIDs) }
            })
            .opacity(drag.lifted?.item == .card(card.id) ? 0 : 1)
            .place(of: .card(card.id), in: drag)
    }

    @ViewBuilder private func look(of card: HomeCard) -> some View {
        if case .account(let id) = card.id, let account = store.ledger.account(id), store.ledger.loan(id) != nil, store.ledger.owed(on: id, store.today) != nil {
            LoanCard(account: account)
        } else if case .account(let id) = card.id, let account = store.ledger.account(id), account.group != .creditCard {
            AccountCard(name: account.name, symbol: account.group.symbol, color: account.group.color, balance: store.ledger.balance(of: id, on: store.today),
                        footnote: store.confirmedLabel(.account(id)))
        } else {
            CreditCardCard(name: store.title(of: card.id), line: store.ledger.creditLine(card.id, on: store.today), footnote: footnote(card.id))
        }
    }

    private func name(of card: HomeCard) -> String {
        if case .account(let id) = card.id { store.ledger.account(id)?.name ?? "" } else { store.title(of: card.id) }
    }

    private func open(_ card: HomeCard) {
        guard !isEditing else { return }
        if case .account(let id) = card.id, store.ledger.account(id)?.group != .creditCard {
            if store.ledger.balance(of: id, on: store.today) == nil { router.sheet = .confirm(.account(id)) } else { router.path.append(.account(id)) }
        } else if store.ledger.creditLine(card.id, on: store.today) == nil {
            router.sheet = store.sheetToSet(card.id)
        } else {
            router.path.append(.creditLine(card.id))
        }
    }

    private func footnote(_ id: CreditLine.ID) -> String? {
        let names = store.ledger.cards(in: id).map(\.name)
        let shared: String? = if case .limitGroup = id { names.count > 2 ? "\(names.count) cards" : names.joined(separator: ", ") } else { nil }
        return [shared, store.confirmedLabel(id.target)].compactMap(\.self).joined(separator: "\n")
    }

    // MARK: Moving

    /// What a finger here would drag. A section by its title, and only while editing, where the title shows a handle.
    private func item(at screen: CGPoint) -> (item: HomeDrag.Item, part: HomeLayout.Part)? {
        let point = drag.onPage(screen)
        for part in shownParts {
            let item = HomeDrag.Item.part(part)
            guard let frame = drag.frames[item], frame.contains(point) else { continue }
            guard item.isSection else { return (item, part) }
            if let card = cards(in: part).first(where: { drag.frames[.card($0.id)]?.contains(point) == true }) { return (.card(card.id), part) }
            return isEditing && point.y < frame.minY + 40 ? (item, part) : nil
        }
        return nil
    }

    private func dragged(_ phase: HoldAndDrag.Phase, to screen: CGPoint) {
        switch phase {
        case .start:
            guard let (item, part) = item(at: screen) else { return }
            if case .card = item { drag.lift(item, at: screen, cards: cards(in: part)) } else { drag.lift(item, at: screen, parts: shownParts) }
        case .move: drag.move(to: screen)
        case .end: drag.drop { save(cards: drag.cards, parts: drag.parts) }
        case .cancel: drag.cancel()
        }
    }

    private func save(cards: [HomeCard], parts: [HomeLayout.Part]) {
        if !parts.isEmpty { layout.setOrder(parts) }
        let order = store.ledger.accountOrder(putting: cards)
        if order != store.ledger.accounts.map(\.id) { router.attempt { try store.reorder(order) } }
    }

    /// The same without dragging, for VoiceOver. Nil when it is already first or last.
    private func move(_ part: HomeLayout.Part, by step: Int) -> (() -> Void)? {
        swapped(part, in: shownParts, by: step).map { order in { withAnimation(.snappy) { save(cards: [], parts: order) } } }
    }

    private func move(_ card: HomeCard, in part: HomeLayout.Part, by step: Int) -> (() -> Void)? {
        swapped(card, in: cards(in: part), by: step).map { order in { withAnimation(.snappy) { save(cards: order, parts: []) } } }
    }

    private func swapped<Element: Equatable>(_ element: Element, in all: [Element], by step: Int) -> [Element]? {
        guard let now = all.firstIndex(of: element), all.indices.contains(now + step) else { return nil }
        var order = all
        order.swapAt(now, now + step)
        return order
    }

    /// The card under the finger, above everything else.
    @ViewBuilder private var floating: some View {
        if let lifted = drag.lifted {
            Group {
                switch lifted.item {
                case .card(let id): if let card = drag.cards.first(where: { $0.id == id }) { look(of: card) }
                case .part(let part):
                    if lifted.item.isSection {
                        HStack { Text(part.title).textStyle(.title).foregroundStyle(Color.textPrimary); Spacer(minLength: 8); handle }
                            .frame(maxHeight: .infinity).padding(.horizontal, 16).card(padding: 0)
                    } else {
                        look(of: part)
                    }
                }
            }
            .frame(width: lifted.size.width, height: lifted.size.height)
            .background(Color.appBackground, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
            .compositingGroup()
            .shadow(color: .black.opacity(0.18), radius: 18, y: 8)
            .scaleEffect(1.03)
            .position(drag.center)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .transition(.identity)
        }
    }
}

extension HomeLayout.Part {
    var title: String {
        switch self {
        case .bills: "Due soon"
        case .budget: "Budget"
        case .regular: "Subscriptions and EMIs"
        case .loans: "Loans"
        case .accounts: "Accounts"
        case .cards: "Cards"
        case .others: "Other"
        case .family: "Family"
        case .familyCards: "Family cards"
        }
    }

    /// What the button next to the title adds.
    var groupToAdd: AccountGroup? {
        switch self {
        case .accounts: .bank
        case .cards: .creditCard
        default: nil
        }
    }
}

/// Stands where the bills go while Home is edited, also when nothing is due.
private struct BillsPlace: View {
    var body: some View {
        HStack(spacing: 12) {
            IconTile(symbol: "calendar", color: .iconViolet)
            VStack(alignment: .leading, spacing: 2) {
                Text("Due soon").textStyle(.row).foregroundStyle(Color.textPrimary)
                Text("Shows up when a card bill is due").textStyle(.label).foregroundStyle(Color.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .card()
    }
}

/// Hides a card from Home or brings it back, on its corner while Home is edited.
private struct EyeButton: ViewModifier {
    let name: String
    let isOn: Bool
    let isOffHome: Bool
    let action: () -> Void

    func body(content: Content) -> some View {
        content
            .opacity(isOn && isOffHome ? 0.4 : 1)
            .overlay(alignment: .topTrailing) {
                if isOn {
                    Button { withAnimation(.snappy) { action() } } label: {
                        Image(systemName: isOffHome ? "eye.slash" : "eye").font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(isOffHome ? Color.textSecondary : .accentText)
                            .contentTransition(.symbolEffect(.replace))
                            .frame(width: 32, height: 32)
                            .background(Color.raised, in: Circle())
                            .overlay(Circle().strokeBorder(Color.cardBorder))
                            .shadow(color: .black.opacity(0.1), radius: 4, y: 1)
                            .frame(width: 48, height: 48)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .offset(x: 18, y: -18)
                    .accessibilityLabel(isOffHome ? "Show \(name) on Home" : "Hide \(name) from Home")
                    .transition(.scale.combined(with: .opacity))
                }
            }
    }
}

private struct MoveActions: ViewModifier {
    let isOn: Bool
    let up: (() -> Void)?
    let down: (() -> Void)?

    func body(content: Content) -> some View {
        content.accessibilityActions {
            if isOn {
                if let up { Button("Move up", action: up) }
                if let down { Button("Move down", action: down) }
            }
        }
    }
}
