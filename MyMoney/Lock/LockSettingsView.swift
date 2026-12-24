import MoneyCore
import SwiftUI

struct LockSettingsView: View {
    @Environment(Locker.self) private var locker

    var body: some View {
        let method = LockMethod.current
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle(isOn: Binding { locker.lock.isOn } set: { locker.turn(on: $0) }) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Lock MyMoney").textStyle(.row).foregroundStyle(Color.textPrimary)
                            Text("Opens with \(method.asked)").textStyle(.label).foregroundStyle(Color.textSecondary)
                        }
                    }
                    .tint(.accent)
                    .disabled(locker.isAsking)
                    .card(padding: 14)
                    if let problem = locker.problem { Text(problem).textStyle(.label).foregroundStyle(Color.danger) }
                }
                if locker.lock.isOn {
                    TitledSection(title: "Lock after leaving the app") {
                        VStack(spacing: 0) {
                            ForEach(AppLock.Delay.allCases, id: \.self, content: row)
                        }
                    }
                }
                Text("While the lock is on, the app switcher doesn't show your figures. Widgets on your Home Screen still do, except while the iPhone itself is locked. Backup and spreadsheet files stay readable for anyone who has them.")
                    .textStyle(.label).foregroundStyle(Color.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Metrics.margin)
            .padding(.vertical, 14)
        }
        .scrollIndicators(.hidden)
        .background(Color.appBackground.ignoresSafeArea())
        .navigationTitle("\(method.name) lock")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ delay: AppLock.Delay) -> some View {
        let isSelected = locker.delay == delay
        return Button { locker.delay = delay } label: {
            HStack(spacing: 12) {
                Text(delay.title).textStyle(.row).foregroundStyle(Color.textPrimary)
                Spacer(minLength: 8)
                if isSelected { Image(systemName: "checkmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.accentText).accessibilityHidden(true) }
            }
            .padding(.vertical, 6)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

extension LockMethod {
    /// Inside a sentence.
    var asked: String {
        switch self {
        case .faceID, .touchID: "\(name) or your iPhone's passcode"
        case .passcode: "your iPhone's passcode"
        }
    }
}

extension AppLock.Delay {
    var title: String {
        switch self {
        case .rightAway: "Right away"
        case .minute: "After 1 minute"
        case .fiveMinutes: "After 5 minutes"
        }
    }
}
