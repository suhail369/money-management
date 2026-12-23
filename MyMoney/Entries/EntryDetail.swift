import MoneyCore
import MoneyStorage
import SwiftUI

/// Everything about one entry, and what can be done with it.
struct EntryDetail: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    let entry: LedgerEntry

    var body: some View {
        let rule = store.ledger.repeatRule(for: entry), star = store.star(for: entry)
        VStack(alignment: .leading, spacing: 14) {
            Text(store.title(of: EntryTemplate(entry)))
                .textStyle(.title).foregroundStyle(Color.textPrimary).padding(.trailing, 40).accessibilityAddTraits(.isHeader)
            AmountText(amount: entry.amount)
            VStack(spacing: 8) {
                EntryFacts(entry: EntryTemplate(entry))
                if let original = entry.original { DetailLine(title: entry.kind == .expense ? "Paid" : "Received", value: original.text(for: entry.amount)) }
                DetailLine(title: "Date", value: entry.day.title(today: store.today))
                if let rule { repeatLine(rule) }
            }
            if !entry.photoIDs.isEmpty { photos }
            if !entry.details.isEmpty { Text(entry.details).textStyle(.body).foregroundStyle(Color.textPrimary) }
            ActionTiles {
                if entry.emi == nil {
                    ActionTile(symbol: "doc.on.doc", title: "Copy", action: copy)
                    ActionTile(symbol: star == nil ? "star" : "star.fill", title: star == nil ? "Star" : "Starred", action: toggleStar)
                        .accessibilityAddTraits(star == nil ? [] : .isSelected)
                        .accessibilityHint(star == nil ? "Keeps it in Quick add, with its amount" : "Takes it out of Quick add")
                        .sensoryFeedback(.selection, trigger: star == nil)
                }
                if rule == nil, entry.kind != .refund, entry.emi == nil {
                    ActionTile(symbol: "repeat", title: "Repeat") { (router.opened, router.sheet) = (nil, .repeatEntry(entry)) }
                }
                if rule == nil, entry.kind == .expense, store.ledger.account(entry.accountID)?.group == .creditCard {
                    ActionTile(symbol: "calendar.badge.clock", title: "EMI") { edit(onEMI: true) }.accessibilityLabel("Turn into EMI")
                }
            }
            HStack(spacing: 10) {
                Button("Delete", action: delete).buttonStyle(.pill(.blocked))
                Button("Edit") { edit() }.buttonStyle(.pill())
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var photos: some View {
        HStack(spacing: 10) {
            ForEach(Array(entry.photoIDs.enumerated()), id: \.element) { index, id in
                Button { router.photos = ShownPhotos(entry: entry, first: id) } label: { PhotoThumbnail(id: id) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Photo \(index + 1) of \(entry.photoIDs.count)")
                    .accessibilityHint("Fills the screen")
            }
        }
    }

    /// Opens what it repeats, to change or stop it.
    private func repeatLine(_ rule: RepeatRule) -> some View {
        Button { (router.opened, router.openedRepeat) = (nil, rule) } label: {
            HStack(spacing: 6) {
                DetailLine(title: "Repeats", value: store.text(of: rule))
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.textLargeMuted).accessibilityHidden(true)
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, -8)
        .accessibilityHint("Shows the repeating entry")
    }

    /// Nothing is saved until the user does.
    private func copy() {
        let draft = store.ledger.draft(EntryTemplate(entry), on: router.dayToAddOn ?? store.today, categories: store.categories)
        (router.opened, router.sheet) = (nil, .entry(draft, isNew: true))
    }

    private func toggleStar() {
        router.attempt {
            if let star = store.star(for: entry) { try store.unstar(star.id) } else { try store.star(EntryTemplate(entry)) }
        }
    }

    private func edit(onEMI: Bool = false) {
        var draft = store.ledger.draft(editing: entry)
        if onEMI { draft.emi = EMITerms() }
        router.opened = nil
        router.sheet = .entry(draft, isNew: false)
    }

    private func delete() {
        router.opened = nil
        router.attempt {
            let undo = store.undo(of: entry.id)
            try store.delete(entryID: entry.id)
            let next = store.ledger.repeatRule(for: entry).flatMap { store.ledger.isPaused($0) ? nil : $0.next.title(today: store.today) }
            router.say(next.map { "Deleted. Next one: \($0)" } ?? "Deleted") { [store, router] in router.attempt { try store.send(undo) } }
        }
    }
}

/// Small actions side by side, or two by two when the text is large.
struct ActionTiles<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var size
    @ViewBuilder let content: Content

    var body: some View {
        if size.isAccessibilitySize {
            LazyVGrid(columns: [GridItem(spacing: 8), GridItem()], spacing: 8) { content }
        } else {
            HStack(spacing: 8) { content }
        }
    }
}

struct ActionTile: View {
    @Environment(\.dynamicTypeSize) private var size
    let symbol: String
    let title: String
    let action: () -> Void

    var body: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(spacing: 5))
        Button(action: action) {
            layout {
                Image(systemName: symbol).font(.system(size: 17, weight: .medium)).foregroundStyle(Color.accentText).frame(height: 20).accessibilityHidden(true)
                Text(title).textStyle(.label).fontWeight(.medium).foregroundStyle(Color.textPrimary).lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 58)
            .background(Color.track, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
