import SwiftUI

/// Light or dark colours, chosen in Settings.
/// Set on the windows, because the lock's cover is a window of its own, which `preferredColorScheme` doesn't reach.
enum Appearance: String, CaseIterable {
    case automatic, light, dark

    static let key = "appearance"

    /// Read each time, because iOS can start the app early, when its settings can't be read yet.
    private static var chosen: Appearance { UserDefaults.standard.string(forKey: key).flatMap(Appearance.init) ?? .automatic }

    /// Gives every window its colours just before it shows, so none starts in the wrong ones.
    @MainActor static func followWindows() {
        NotificationCenter.default.addObserver(forName: UIWindow.didBecomeVisibleNotification, object: nil, queue: nil) { notification in
            let window = notification.object as? UIWindow
            MainActor.assumeIsolated { window?.overrideUserInterfaceStyle = chosen.style }
        }
    }

    /// Changes the windows that are there already.
    @MainActor func apply() {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows { window.overrideUserInterfaceStyle = style }
        }
    }

    private var style: UIUserInterfaceStyle {
        switch self {
        case .automatic: .unspecified
        case .light: .light
        case .dark: .dark
        }
    }

    var title: String {
        switch self {
        case .automatic: "Automatic"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var detail: String {
        switch self {
        case .automatic: "Light or dark, like your iPhone"
        case .light: "Always light"
        case .dark: "Always dark"
        }
    }
}

/// Switches at once, so the result shows right behind it.
struct AppearanceRow: View {
    @AppStorage(Appearance.key) private var appearance = Appearance.automatic

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                IconTile(symbol: "circle.lefthalf.filled", color: .iconBlack, shape: .round)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Appearance").textStyle(.row).foregroundStyle(Color.textPrimary)
                    Text(appearance.detail).textStyle(.label).foregroundStyle(Color.textSecondary)
                }
            }
            .frame(minHeight: 60)
            .accessibilityElement(children: .combine)
            SegmentedPill(options: Appearance.allCases, selection: $appearance) { $0.title }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Appearance")
        }
        .padding(.bottom, 6)
        .onChange(of: appearance) { appearance.apply() }
    }
}
