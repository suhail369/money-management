import LocalAuthentication
import MoneyCore
import Observation
import SwiftUI

/// Covers the app while it is locked or not in use, and asks the iPhone who is there.
/// The cover is a window of its own, because sheets sit above everything in the app's window.
@MainActor @Observable
final class Locker {
    private enum Key { static let isOn = "lockIsOn", delay = "lockDelay" }

    private(set) var lock = AppLock()
    /// Why the last try failed. Nil when it was only cancelled.
    private(set) var problem: String?
    /// The question on screen now.
    private var question: LAContext?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var cover: UIWindow?
    @ObservationIgnored private var isInUse = false
    /// Asks by itself once after opening the app. More often would never let go of someone who cancels.
    @ObservationIgnored private var asksWhenInUse = false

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

    var isAsking: Bool { question != nil }

    var delay: AppLock.Delay {
        get { lock.delay }
        set {
            lock.delay = newValue
            defaults.set(newValue.rawValue, forKey: Key.delay)
        }
    }

    func unlock() async {
        guard lock.isLocked, await isOwner(reason: "Unlock MyMoney") else { return }
        lock.unlock()
        refresh()
    }

    /// Asks first. Turning it on then shows that unlocking works, and nobody else can turn it off.
    func turn(on: Bool) async {
        guard await isOwner(reason: on ? "Turn on the lock" : "Turn off the lock") else { return }
        lock.turn(on: on)
        defaults.set(lock.isOn, forKey: Key.isOn)
        refresh()
    }

    private func isOwner(reason: String) async -> Bool {
        guard question == nil else { return false }
        let context = LAContext()
        question = context
        problem = nil
        do {
            try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
            // An answer that comes after the app was left doesn't count.
            guard question === context else { return false }
            question = nil
            return true
        } catch {
            if question === context {
                question = nil
                problem = Self.text(for: error)
                refresh()
            }
            return false
        }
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
        lock = AppLock(isOn: defaults.bool(forKey: Key.isOn), delay: AppLock.Delay(rawValue: defaults.integer(forKey: Key.delay)) ?? .rightAway)
        asksWhenInUse = true
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.accessibilityViewIsModal = true
        window.rootViewController = UIHostingController(rootView: LockScreen().environment(self))
        cover = window
        refresh()
    }

    @objc private func comeBack() {
        lock.comeBack(at: .now)
        asksWhenInUse = true
        refresh()
    }

    @objc private func start() {
        isInUse = true
        refresh()
        guard asksWhenInUse else { return }
        asksWhenInUse = false
        Task { await unlock() }
    }

    @objc private func pause() {
        isInUse = false
        refresh()
    }

    @objc private func leave() {
        question?.invalidate()
        question = nil
        lock.leave(at: .now)
        refresh()
    }

    private func refresh() {
        guard let cover else { return }
        let appWindows = cover.windowScene?.windows.filter { $0 !== cover } ?? []
        // The question itself also takes the app out of use.
        let hides = lock.hides(isInUse: isInUse || isAsking)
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
