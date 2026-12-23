import MoneyCore
import MoneyStorage
import SwiftUI

/// Edits a limit that several cards share, and which cards they are.
struct LimitGroupForm: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router

    let group: LimitGroup
    @State private var name: String
    @State private var limit: Money?
    @State private var available: Money?
    @State private var cardIDs: Set<UUID>?

    init(group: LimitGroup) {
        self.group = group
        _name = State(initialValue: group.name)
        _limit = State(initialValue: group.limit)
    }

    private var chosen: Set<UUID> { cardIDs ?? Set(store.ledger.cards(in: .limitGroup(group.id)).map(\.id)) }

    var body: some View {
        FormSheet(title: "Shared limit", buttonTitle: "Save", edited: [name, limit, available, cardIDs], save: save) {
            FormField(label: "Name") { TextField("", text: $name).autocorrectionDisabled().accessibilityLabel("Name") }
            LimitFields(limit: $limit, available: $available,
                        asksAvailable: limit != group.limit || store.ledger.latestCheckpoint(for: .limitGroup(group.id)) == nil, target: .limitGroup(group.id))
            CardTicks(title: "Cards using this limit", cards: store.ledger.accounts.filter { $0.group == .creditCard }, groupID: group.id, chosen: chosen) { cardIDs = $0 }
            if chosen.isEmpty {
                Text("Saving with no cards removes this shared limit.").textStyle(.label).foregroundStyle(Color.warning)
            }
        }
    }

    private func save() throws {
        try store.save(LimitGroup(id: group.id, name: name, limit: limit ?? .zero), cardIDs: chosen, available: available)
        if chosen.isEmpty { router.path = router.path.filter { $0 != .creditLine(.limitGroup(group.id)) } }
        router.say("Saved")
    }
}

/// The cards that can share a limit, each with a tick.
struct CardTicks: View {
    @Environment(MoneyStore.self) private var store
    let title: String
    let cards: [Account]
    /// The limit they would share. Nil for a new one.
    let groupID: UUID?
    let chosen: Set<UUID>
    let onChange: (Set<UUID>) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).textStyle(.row).foregroundStyle(Color.textPrimary).padding(.top, 8).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(cards) { card in
                    CheckRow(title: card.name, detail: elsewhere(card), isOn: chosen.contains(card.id)) { onChange(chosen.symmetricDifference([card.id])) }
                }
            }
        }
    }

    private func elsewhere(_ card: Account) -> String? {
        guard let id = card.limitGroupID, id != groupID else { return nil }
        return "Now shares \(store.title(of: .limitGroup(id)))"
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
