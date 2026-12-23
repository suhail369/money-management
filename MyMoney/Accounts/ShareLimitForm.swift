import MoneyCore
import MoneyStorage
import SwiftUI

/// Tells the app which cards have one limit together: tick them, then check the figures it fills in.
struct ShareLimitForm: View {
    private enum Step { case cards, figures }

    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    /// The shared limit it was opened from.
    private let openedID: UUID?
    /// Those ticked at the start come first, then cards with a similar name.
    private let order: [UUID]
    @State private var step: Step
    @State private var chosen: Set<UUID>
    /// Used when the limit is new.
    @State private var newID = UUID()
    // What the user typed. Nil while it still is what the app filled in.
    @State private var typedName: String?
    @State private var typedLimit: Money??
    @State private var typedLeft: Money??
    @State private var problem: String?
    @State private var asksToStop = false

    /// Nil starts with no card ticked.
    init(from line: CreditLine.ID?, in ledger: Ledger) {
        let ticked = Set(line.map { ledger.cards(in: $0).map(\.id) } ?? [])
        openedID = if case .limitGroup(let id) = line { id } else { nil }
        let cards = ledger.accounts.filter { $0.group == .creditCard }, names = cards.filter { ticked.contains($0.id) }.map(\.name)
        func place(_ card: Account) -> Int { ticked.contains(card.id) ? 0 : names.contains { LimitGroup.areSimilar($0, card.name) } ? 1 : 2 }
        order = (0...2).flatMap { rank in cards.filter { place($0) == rank } }.map(\.id)
        _chosen = State(initialValue: ticked)
        _step = State(initialValue: ticked.count > 1 ? .figures : .cards)
    }

    private var known: SharedLimit { store.ledger.sharedLimit(of: chosen, keeping: openedID, on: store.today) }
    private var cards: [Account] { order.compactMap { store.ledger.account($0) } }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Shared limit")
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch step {
                    case .cards: ticks
                    case .figures: figures(known)
                    }
                }
                .padding(.horizontal, Metrics.margin)
                .padding(.vertical, 8)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            switch step {
            case .cards: SaveButton(title: chosen.isEmpty ? "Tick 2 cards" : chosen.count == 1 ? "Tick one more card" : "Next", isEnabled: chosen.count > 1, problem: $problem) { go(to: .figures) }
            case .figures:
                let missing = missing(known)
                SaveButton(title: missing ?? "Save", isEnabled: missing == nil, problem: $problem, action: save)
            }
        }
        .onChange(of: [typedName, typedLimit, typedLeft, chosen] as [AnyHashable?]) { problem = nil }
        .confirmationDialog("Stop sharing this limit?", isPresented: $asksToStop, titleVisibility: .visible) {
            Button("Stop sharing", role: .destructive, action: stop)
        } message: {
            Text("Each card then has its own limit. Home asks for it if it isn't set. Your entries stay as they are.")
        }
    }

    private func go(to step: Step) { withAnimation(.snappy) { self.step = step } }

    // MARK: Which cards

    @ViewBuilder private var ticks: some View {
        question("Which cards have one limit together?", "Spending on one of them lowers what is left for all of them.")
        // A hidden card is left out, unless it is on this limit.
        let shown = cards.filter { !$0.isHidden || chosen.contains($0.id) }
        VStack(spacing: 0) {
            ForEach(shown) { card in
                if card.id != shown.first?.id { DashedLine() }
                CheckRow(title: card.name, detail: detail(card), isOn: chosen.contains(card.id)) { toggle(card) }
            }
        }
        .card(padding: 14)
        if shown.count < 2 {
            Text("Add your other card first. Then you can tick it here.").textStyle(.label).foregroundStyle(Color.textSecondary).padding(.horizontal, 14)
        }
        stopButton
    }

    /// One limit is one limit, so a card brings those it shares with already.
    private func toggle(_ card: Account) {
        if chosen.contains(card.id) { chosen.remove(card.id) } else { chosen.formUnion(store.ledger.cardsSharing(with: card.id)) }
    }

    private func detail(_ card: Account) -> String {
        if let openedID, card.limitGroupID == openedID { return "On this limit" }
        let others = store.ledger.cardsSharing(with: card.id).subtracting([card.id])
        if !others.isEmpty { return "Shares with \(cards.filter { others.contains($0.id) }.map(\.name).formatted(.list(type: .and)))" }
        guard let id = store.ledger.lineNow(.account(card.id)) else { return "" }
        if let line = store.ledger.creditLine(id, on: store.today) { return "\(line.left.formatted()) left of \(line.limit.formatted())" }
        return card.creditLimit > .zero ? "Limit \(card.creditLimit.formatted())" : "No limit set yet"
    }

    private func question(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).textStyle(.title).foregroundStyle(Color.textPrimary).accessibilityAddTraits(.isHeader)
            Text(detail).textStyle(.body).foregroundStyle(Color.textSecondary)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Its figures

    @ViewBuilder private func figures(_ known: SharedLimit) -> some View {
        let names = cards.filter { chosen.contains($0.id) }.map(\.name), limit = limit(known), left = left(known)
        if known.limit == nil {
            question("What is the limit?", "Enter it once, for all of these cards.")
        } else if known.used == nil {
            question("How much of it is left?", "Enter the figure your bank app shows now.")
        } else {
            question("Is this right?", "Compare it with your bank app, and correct what is different.")
        }
        Button { go(to: .cards) } label: {
            HStack(spacing: 12) {
                IconTile(symbol: "creditcard.fill", color: .iconBlack)
                Text(names.formatted(.list(type: .and))).textStyle(.row).foregroundStyle(Color.textPrimary).multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Text("Change").textStyle(.row).foregroundStyle(Color.accentText)
            }
            .card(padding: 14)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Changes which cards share the limit")
        LimitFields(limit: Binding { limit } set: { typedLimit = .some($0) }, available: Binding { left } set: { typedLeft = .some($0) }, asksAvailable: true)
        FormField(label: "Name on Home") {
            TextField("", text: Binding { typedName ?? known.name } set: { typedName = $0 }).autocorrectionDisabled().accessibilityLabel("Name on Home")
        }
        preview(known, names, limit, left)
        stopButton
    }

    /// How Home will show it, so it is clear before saving.
    private func preview(_ known: SharedLimit, _ names: [String], _ limit: Money?, _ left: Money?) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(alignment: .top, spacing: Metrics.cardGap))
        let line = limit.flatMap { limit in left.flatMap { limit > .zero ? CreditLine(id: .limitGroup(newID), limit: limit, used: limit - $0) : nil } }
        return VStack(alignment: .leading, spacing: 10) {
            Text("On Home").textStyle(.title).foregroundStyle(Color.textPrimary).accessibilityAddTraits(.isHeader)
            layout {
                CreditCardCard(name: typedName ?? known.name, line: line, footnote: names.count > 2 ? "\(names.count) cards" : names.joined(separator: ", ")).frame(maxWidth: .infinity)
                Text("One card on Home for \(names.count == 2 ? "both" : "all \(names.count)"). You still choose the card itself when you add a spend.")
                    .textStyle(.body).foregroundStyle(Color.textSecondary).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 14)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 4)
    }

    private func limit(_ known: SharedLimit) -> Money? { typedLimit ?? known.limit }

    /// What is used stays the same when the limit is corrected, so what is left moves along.
    private func left(_ known: SharedLimit) -> Money? { typedLeft ?? known.left(of: limit(known)) }

    /// Without a new figure, the day it was confirmed stays too.
    private func isConfirming(_ known: SharedLimit) -> Bool {
        known.group == nil || known.used == nil || typedLeft != nil || limit(known) != known.limit
    }

    /// What the button asks for before it can save.
    private func missing(_ known: SharedLimit) -> String? {
        if (limit(known) ?? .zero) <= .zero { return "Enter the limit" }
        return isConfirming(known) && left(known) == nil ? "Enter what is left" : nil
    }

    private func save() throws {
        let known = known
        try store.save(LimitGroup(id: known.group?.id ?? newID, name: typedName ?? known.name, limit: limit(known) ?? .zero),
                       cardIDs: chosen, available: isConfirming(known) ? left(known) : nil)
        router.follow(store.ledger)
        router.say("\(chosen.count) cards share this limit")
        dismiss()
    }

    // MARK: Stop

    @ViewBuilder private var stopButton: some View {
        if openedID != nil { Button("Stop sharing") { asksToStop = true }.buttonStyle(.pill(.blocked)).padding(.top, 4) }
    }

    private func stop() {
        guard let group = store.ledger.groups.first(where: { $0.id == openedID }) else { return }
        do {
            try store.save(group, cardIDs: [], available: nil)
            router.follow(store.ledger)
            router.say("The limit is no longer shared")
            dismiss()
        } catch { problem = error.localizedDescription }
    }
}

/// Opens the form above. Reads the same wherever a card is shown.
struct ShareLimitRow: View {
    var title = "Share limit with another card"
    var detail = "For cards that have one limit together"
    /// Outlined like the fields around it in a form.
    var isBoxed = true
    let action: () -> Void

    var body: some View {
        let row = ChoiceRow(title: title, detail: detail, symbol: "link", color: .iconViolet, action: action)
        if isBoxed { row.padding(.vertical, -8).card(padding: 14) } else { row }
    }
}

/// A credit limit with its available part beside it, so the keyboard never hides one of them.
struct LimitFields: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Binding var limit: Money?
    @Binding var available: Money?
    let asksAvailable: Bool
    /// What is left of the limit, shown when it isn't asked for. Nil for one that isn't saved yet.
    var target: Checkpoint.Target?

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 16)) : AnyLayout(HStackLayout(spacing: Metrics.cardGap))
        VStack(alignment: .leading, spacing: 6) {
            layout {
                MoneyField(label: "Credit limit", amount: $limit)
                if asksAvailable { MoneyField(label: "Available now", amount: $available) }
            }
            if asksAvailable {
                Text("Look for \u{201C}Available limit\u{201D} in your bank app.").textStyle(.label).foregroundStyle(Color.textSecondary).padding(.horizontal, 14)
            } else if let target {
                FigureField(target: target).padding(.top, 10)
            }
        }
    }
}

/// Row with a tick, for choosing several things.
struct CheckRow: View {
    @Environment(\.dynamicTypeSize) private var textSize
    let title: String
    var detail: String?
    var trailing: String?
    let isOn: Bool
    let onToggle: () -> Void

    /// Two lines of very large text hold only a few words.
    private var lines: Int? { textSize.isAccessibilitySize ? nil : 2 }

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 12) {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22)).foregroundStyle(isOn ? Color.accentText : .textLargeMuted).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).textStyle(.row).foregroundStyle(Color.textPrimary).lineLimit(lines)
                    if let detail { Text(detail).textStyle(.label).foregroundStyle(Color.textSecondary).lineLimit(lines) }
                }
                Spacer(minLength: 8)
                if let trailing { Text(trailing).textStyle(.row).foregroundStyle(Color.textPrimary).lineLimit(1).layoutPriority(1) }
            }
            .padding(.vertical, 5)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }
}
