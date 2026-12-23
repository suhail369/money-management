import SwiftUI

/// Covers everything. Without the words and the button it is what the app switcher shows.
struct LockScreen: View {
    @Environment(Locker.self) private var locker

    var body: some View {
        let isLocked = locker.lock.isLocked
        VStack(spacing: 14) {
            // High up, because iOS asks for Face ID in the middle of the screen.
            Spacer().frame(maxHeight: 90)
            Image(systemName: "lock.fill")
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(Color.onAccent)
                .frame(width: 76, height: 76)
                .background(Color.accent, in: Circle())
                .accessibilityHidden(true)
            if isLocked {
                Text("MyMoney is locked").textStyle(.title).foregroundStyle(Color.textPrimary).accessibilityAddTraits(.isHeader)
                if let problem = locker.problem { Text(problem).textStyle(.body).foregroundStyle(Color.textSecondary) }
            }
            Spacer()
            if isLocked {
                let method = LockMethod.current
                Button("Unlock with \(method == .passcode ? "your passcode" : method.name)") { Task { await locker.unlock() } }
                    .buttonStyle(.pill())
                    .disabled(locker.isAsking)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, Metrics.margin)
        .padding(.bottom, 14)
        .background(Color.appBackground.ignoresSafeArea())
    }
}
