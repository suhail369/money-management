import MoneyCore
import SwiftUI

/// Shows every part of the design system on sample screens.
struct GalleryView: View {
    enum Page: String, CaseIterable { case home = "Home", entry = "Entry", streak = "Streak", parts = "Parts" }

    @State private var store = SampleStore()
    @State private var page = Page.home
    @State private var scheme: ColorScheme?
    @State private var showsSaved = false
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
            case .home: SampleHome(store: store, onAdd: { page = .entry }, onStreak: { page = .streak })
            case .entry: SampleEntry(store: store, onSaved: saved)
            case .streak: SampleStreak(store: store)
            case .parts: PartsPage()
            }
        }
        .background(Color.appBackground.ignoresSafeArea())
        .overlay(alignment: .top) {
            if showsSaved {
                StatusPill(message: "Saved", actionTitle: "Undo") {
                    store.undoLastSave()
                    withAnimation(.snappy) { showsSaved = false }
                }
                .padding(.top, 4)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .task(id: showsSaved) {
            guard showsSaved, (try? await Task.sleep(for: .seconds(4))) != nil else { return }
            withAnimation(.snappy) { showsSaved = false }
        }
        .preferredColorScheme(scheme)
    }

    private func saved() {
        page = .home
        withAnimation(.snappy) { showsSaved = true }
    }
}

#Preview { GalleryView() }
