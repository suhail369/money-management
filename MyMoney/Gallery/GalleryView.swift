import MoneyCore
import SwiftUI

/// Shows every part of the design system on sample screens.
struct GalleryView: View {
    enum Page: String, CaseIterable { case home = "Home", streak = "Streak", parts = "Parts" }

    @State private var store = SampleStore()
    @State private var page = Page.home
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
            case .home: SampleHome(store: store) { page = .streak }
            case .streak: SampleStreak(store: store)
            case .parts: PartsPage()
            }
        }
        .background(Color.appBackground.ignoresSafeArea())
        .preferredColorScheme(scheme)
    }
}

#Preview { GalleryView() }
