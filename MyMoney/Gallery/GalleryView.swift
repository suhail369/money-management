import MoneyCore
import MoneyStorage
import SwiftUI

/// Shows every part of the design system on sample screens.
struct GalleryView: View {
    enum Page: String, CaseIterable { case entry = "New entry", home = "Home", streak = "Streak", parts = "Parts" }

    @State private var store = SampleStore()
    @State private var page = Page.entry
    @State private var scheme: ColorScheme?
    @Environment(\.colorScheme) private var systemScheme

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                SegmentedPill(options: Page.allCases, selection: $page) { $0.rawValue }
                Button { scheme = systemScheme == .dark ? .light : .dark } label: {
                    Image(systemName: systemScheme == .dark ? "sun.max.fill" : "moon.fill")
                        .foregroundStyle(Color.textPrimary).frame(width: 44, height: 44).background(Color.track, in: Circle())
                }
                .accessibilityLabel(systemScheme == .dark ? "Use light colours" : "Use dark colours")
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.vertical, 6)

            switch page {
            case .entry: EntryStylePage()
            case .home: SampleHome(store: store) { page = .streak }
            case .streak: SampleStreak(store: store)
            case .parts: PartsPage()
            }
        }
        .background(Color.appBackground.ignoresSafeArea())
        .preferredColorScheme(scheme)
    }
}

/// Lets the user try the entry screens. The chosen one opens everywhere in the app.
private struct EntryStylePage: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    @AppStorage("entryStyle") private var style = EntryStyle.current

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                VStack(spacing: 0) {
                    ForEach(EntryStyle.allCases, id: \.self) { item in
                        ChoiceRow(title: item.title, detail: item.detail, symbol: item == .steps ? "square.stack" : item == .simple ? "circle" : "list.bullet",
                                  color: .accent, isSelected: item == style) { style = item }
                    }
                }
                .card()
                Button("Try it") { router.sheet = .entry(store.ledger.draft(.expense, on: store.today), isNew: true) }.buttonStyle(.pill())
                Text("The one you choose opens everywhere in the app. What you save with it is a real entry. The other pages here show invented numbers.")
                    .textStyle(.label).foregroundStyle(Color.textSecondary).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.vertical, 12)
        }
    }
}

#Preview { GalleryView() }
