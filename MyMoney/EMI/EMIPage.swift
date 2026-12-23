import MoneyCore
import MoneyStorage
import SwiftUI

extension MoneyStore {
    /// Such as `EMI 3 of 12`, or `12-month EMI` for the purchase itself.
    func emiText(of entry: LedgerEntry) -> String? {
        guard let link = entry.emi, let plan = ledger.plan(link.planID) else { return nil }
        return entry.isEMIPurchase ? "\(plan.count)-month EMI" : "EMI \(link.number) of \(plan.count)"
    }

    func title(of plan: EMIPlan) -> String {
        plan.note.isEmpty ? plan.categoryID.flatMap { categories[$0]?.name } ?? "EMI purchase" : plan.note
    }
}

/// Something bought on EMI, with every instalment. Changes are made here, because the instalments post by themselves.
struct EMIPage: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    let planID: UUID

    var body: some View {
        let plan = store.ledger.plan(planID)
        ScrollView {
            if let plan {
                LazyVStack(alignment: .leading, spacing: 24) {
                    overview(plan)
                    HStack(spacing: 10) {
                        Button("Delete") { delete(plan) }.buttonStyle(.pill(.blocked))
                        Button("Edit") { router.sheet = .entry(store.ledger.draft(editing: plan.purchase), isNew: false) }.buttonStyle(.pill())
                    }
                    TitledSection(title: "Instalments") {
                        LazyVStack(spacing: 0) { ForEach(plan.instalments, id: \.number, content: row) }
                    }
                }
                .padding(.horizontal, Metrics.margin)
                .padding(.vertical, 14)
            }
        }
        .scrollIndicators(.hidden)
        .background(Color.appBackground.ignoresSafeArea())
        .navigationTitle(plan.map(store.title) ?? "")
        .navigationBarTitleDisplayMode(.inline)
        // Deleted, or changed back to a normal purchase.
        .onChange(of: plan == nil) { _, isGone in if isGone { dismiss() } }
    }

    private func overview(_ plan: EMIPlan) -> some View {
        let left = plan.instalments(after: store.today), done = plan.count - left.count
        return VStack(alignment: .leading, spacing: 2) {
            Text("Price").textStyle(.body).foregroundStyle(Color.textSecondary)
            AmountText(amount: plan.purchasePrice)
            TickBar(fraction: Double(done) / Double(plan.count), color: .accentText).padding(.vertical, 10)
            VStack(spacing: 6) {
                DetailLine(title: "Instalments so far", value: "\(done) of \(plan.count)")
                DetailLine(title: "Each month", value: plan.instalmentAmount.formatted())
                if plan.interest > .zero { DetailLine(title: "Interest in all", value: plan.interest.formatted()) }
                DetailLine(title: "Still to come", value: left.map(\.amount).sum().formatted())
                DetailLine(title: "Card", value: store.ledger.account(plan.cardID)?.name ?? "")
                DetailLine(title: "Category", value: plan.categoryID.flatMap { store.categories[$0] }.map(store.categories.fullName) ?? "None")
                DetailLine(title: "Bought", value: plan.purchaseDay.title(today: store.today))
            }
            if !plan.details.isEmpty { Text(plan.details).textStyle(.body).foregroundStyle(Color.textPrimary).padding(.top, 12) }
        }
    }

    private func row(_ instalment: Instalment) -> some View {
        let isDone = instalment.day <= store.today
        return HStack(spacing: 12) {
            if isDone { IconTile(symbol: "checkmark", color: .track, shape: .round) } else { EmojiTile(text: "\(instalment.number)") }
            Text(instalment.day.title(today: store.today)).foregroundStyle(isDone ? Color.textSecondary : .textPrimary)
            Spacer(minLength: 8)
            Text(instalment.amount.formatted()).foregroundStyle(isDone ? Color.textSecondary : .textPrimary).lineLimit(1).layoutPriority(1)
        }
        .textStyle(.row)
        .padding(.vertical, 4)
        .frame(minHeight: 56)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Instalment \(instalment.number), \(instalment.day.title(today: store.today)), \(instalment.amount.formatted())\(isDone ? ", counted" : "")")
    }

    private func delete(_ plan: EMIPlan) {
        router.attempt {
            let undo = store.undo(of: plan.id)
            try store.delete(entryID: plan.id)
            router.say("Deleted with its instalments") { [store, router] in router.attempt { try store.send(undo) } }
        }
    }
}

/// One EMI in a list, with the next instalment.
struct EMILine: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    let plan: EMIPlan

    var body: some View {
        let left = plan.instalments(after: store.today)
        let next = left.first.map { "next \($0.day.title(today: store.today))" }
        Button { router.path.append(.emi(plan.id)) } label: {
            EntryRow(icon: plan.categoryID.flatMap { store.categories[$0] }.map { .emoji(store.categories.icon(for: $0)) } ?? .symbol("calendar", .iconOrange),
                     title: store.title(of: plan), subtitle: ["\(plan.count - left.count) of \(plan.count)", next].compactMap(\.self).joined(separator: ", "),
                     amount: left.first?.amount ?? plan.instalmentAmount, kind: .expense)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows the EMI")
    }
}
