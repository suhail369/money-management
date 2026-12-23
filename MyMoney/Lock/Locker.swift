import LocalAuthentication
import MoneyCore
import Observation
import SwiftUI

/// Covers the app while it is locked or not in use, and asks the iPhone who is there.
/// The cover is a window of its own, because sheets sit above everything in the app's window.
@MainActor @Observable
final class Locker {
    private enum Key { static let isOn = "lockIsOn", delay = "lockDelay" }

    private var flow = LockFlow()

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var cover: UIWindow?
    /// The question on screen now.
    @ObservationIgnored private var context: LAContext?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let center = NotificationCenter.default
        // Not `scenePhase`: that can arrive after iOS took its picture for the app switcher.
        center.addObserver(self, selector: #selector(connect), name: UIScene.willConnectNotification, object: nil)
        center.addObserver(self, selector: #selector(comeBack), name: UIScene.willEnterForegroundNotification, object: nil)
        center.addObserver(self, selector: #selector(start), name: UIScene.didActivateNotification, object: nil)
        center.addObserver(self, selector: #selector(pause), name: UIScene.willDeactivateNotification, object: nil)
        center.addObserver(self, selector: #selector(leave), name: UIScene.didEnterBackgroundNotification, object: nil)
    }

    var lock: AppLock { flow.lock }
    var problem: String? { flow.problem }
    var isAsking: Bool { flow.isAsking }

    var delay: AppLock.Delay {
        get { lock.delay }
        set { send(.delayChosen(newValue)) }
    }

    func unlock() { send(.unlockTapped) }

    func turn(on: Bool) { send(.switched(on: on)) }

    private func send(_ event: LockFlow.Event) {
        let before = lock, effect = flow.take(event)
        // Only what the user changed. After opening the app these are what was just read.
        if case .connected = event {} else { remember(insteadOf: before) }
        refresh()
        switch effect {
        case .ask(let purpose, let number): Task { send(await ask(purpose, number)) }
        case .withdraw:
            context?.invalidate()
            context = nil
        case nil: break
        }
    }

    private func remember(insteadOf before: AppLock) {
        if lock.isOn != before.isOn { defaults.set(lock.isOn, forKey: Key.isOn) }
        if lock.delay != before.delay { defaults.set(lock.delay.rawValue, forKey: Key.delay) }
    }

    private func ask(_ purpose: LockFlow.Purpose, _ number: Int) async -> LockFlow.Event {
        let context = LAContext()
        self.context = context
        let reason = switch purpose {
        case .unlock: "Unlock MyMoney"
        case .turn(let on): on ? "Turn on the lock" : "Turn off the lock"
        }
        do {
            try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
            return .confirmed(number: number)
        } catch { return .refused(number: number, problem: Self.text(for: error)) }
    }

    private static func text(for error: Error) -> String? {
        switch (error as? LAError)?.code {
        case .userCancel, .systemCancel, .appCancel: nil
        case .passcodeNotSet: "This iPhone has no passcode. Set one in the Settings app, then try again."
        case .authenticationFailed: "That didn't work. Try again."
        default: error.localizedDescription
        }
    }

    // MARK: Coming and going

    @objc private func connect(_ notification: Notification) {
        guard let scene = notification.object as? UIWindowScene else { return }
        // Read here, not at launch: iOS can start the app early, when its settings can't be read yet.
        let isOn = defaults.bool(forKey: Key.isOn), delay = AppLock.Delay(rawValue: defaults.integer(forKey: Key.delay)) ?? .rightAway
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.accessibilityViewIsModal = true
        window.rootViewController = UIHostingController(rootView: LockScreen().environment(self))
        cover = window
        send(.connected(isOn: isOn, delay))
    }

    @objc private func comeBack() { send(.cameBack(.now)) }

    @objc private func start() { send(.started) }

    @objc private func pause() { send(.paused) }

    @objc private func leave() { send(.left(.now)) }

    private func refresh() {
        guard let cover else { return }
        let appWindows = cover.windowScene?.windows.filter { $0 !== cover } ?? []
        let hides = flow.hides
        cover.isHidden = !hides
        if hides {
            // The keyboard would stay above the cover, and it suggests words that were just typed.
            UIView.performWithoutAnimation { for window in appWindows { window.endEditing(true) } }
            cover.makeKey()
        } else if cover.isKeyWindow {
            appWindows.first?.makeKey()
        }
    }
}

/// What this iPhone asks for. The passcode always works too.
enum LockMethod {
    case faceID, touchID, passcode

    static var current: LockMethod {
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else { return .passcode }
        return switch context.biometryType {
        case .faceID: .faceID
        case .touchID: .touchID
        default: .passcode
        }
    }

    var name: String {
        switch self {
        case .faceID: "Face ID"
        case .touchID: "Touch ID"
        case .passcode: "Passcode"
        }
    }

    var symbol: String {
        switch self {
        case .faceID: "faceid"
        case .touchID: "touchid"
        case .passcode: "lock.fill"
        }
    }
}
