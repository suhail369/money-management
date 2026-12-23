import Foundation
import MoneyCore
import Observation

/// Bringing back a backup, from choosing the file to having it in the app.
public enum RestoreFlow: StateMachine, Sendable {
    case choosing
    case opening
    /// This file can't be restored.
    case broken(String)
    /// `problem` says why restoring failed. Nothing was replaced then.
    case found(OpenedBackup, problem: String? = nil)
    /// Searches a folder for pictures that aren't on this iPhone.
    case looking(OpenedBackup)
    /// Can take a while, because some may still have to come from iCloud. Closing it now changes nothing.
    case bringingPhotos(OpenedBackup)
    case restoring(OpenedBackup, lostPhotos: Int)
    case restored(OpenedBackup, lostPhotos: Int, Undo)
    /// With what was open, because its card is still on screen for a moment.
    case closed(OpenedBackup?)

    public enum Event: Sendable {
        case fileChosen(URL)
        case opened(OpenedBackup), notOpened(String)
        case folderChosen(URL), looked(OpenedBackup)
        case confirmed, photosBrought(lost: Int)
        case restored(Undo), notRestored(String)
        case closed
    }

    public enum Effect: Sendable {
        case open(URL)
        case look(OpenedBackup, in: URL)
        case bringPhotos(OpenedBackup)
        case restore(Backup)
    }

    public mutating func take(_ event: Event) -> Effect? {
        switch (self, event) {
        case (.choosing, .fileChosen(let file)):
            self = .opening
            return .open(file)
        case (.opening, .opened(let opened)), (.looking, .looked(let opened)): self = .found(opened)
        case (.opening, .notOpened(let problem)): self = .broken(problem)
        case (.found(let opened, _), .folderChosen(let folder)):
            self = .looking(opened)
            return .look(opened, in: folder)
        case (.found(let opened, _), .confirmed):
            self = .bringingPhotos(opened)
            return .bringPhotos(opened)
        case (.bringingPhotos(let opened), .photosBrought(let lost)):
            self = .restoring(opened, lostPhotos: lost)
            return .restore(opened.backup)
        case (.restoring(let opened, let lost), .restored(let undo)): self = .restored(opened, lostPhotos: lost, undo)
        case (.restoring(let opened, _), .notRestored(let problem)): self = .found(opened, problem: problem)
        // Too late once everything is being replaced, and with a broken file there is nothing to stop.
        case (.restoring, .closed), (.restored, .closed), (.broken, .closed): break
        case (_, .closed): self = .closed(opened)
        default: break
        }
        return nil
    }

    public var opened: OpenedBackup? {
        switch self {
        case .choosing, .opening, .broken: nil
        case .closed(let opened): opened
        case .found(let opened, _), .looking(let opened), .bringingPhotos(let opened), .restoring(let opened, _), .restored(let opened, _, _): opened
        }
    }
}

/// Does what restoring a backup asks for.
@MainActor @Observable
public final class Restorer {
    /// The outside world. Tests use a slow or broken one.
    struct Work {
        var open: (URL) async throws -> OpenedBackup
        var look: (OpenedBackup, URL) async -> OpenedBackup
        var bringPhotos: (OpenedBackup) async -> Int
        var restore: (Backup) throws -> Undo
    }

    public private(set) var flow = RestoreFlow.choosing
    @ObservationIgnored private let work: Work
    @ObservationIgnored private let pause: Duration

    public convenience init(backups: Backups) {
        self.init(Work(open: backups.open, look: { await $0.looking(in: $1) }, bringPhotos: backups.bringPhotos, restore: backups.restore), pause: .milliseconds(50))
    }

    init(_ work: Work, pause: Duration) { (self.work, self.pause) = (work, pause) }

    /// Returns when everything this led to is done.
    public func send(_ event: RestoreFlow.Event) async {
        var event = event
        while let effect = flow.take(event) { event = await answer(to: effect) }
    }

    /// Nothing is replaced any more, if that hasn't happened yet.
    public func close() { _ = flow.take(.closed) }

    private func answer(to effect: RestoreFlow.Effect) async -> RestoreFlow.Event {
        switch effect {
        case .open(let file): do { return .opened(try await work.open(file)) } catch { return .notOpened(error.localizedDescription) }
        case .look(let opened, let folder): return .looked(await work.look(opened, folder))
        case .bringPhotos(let opened):
            // Lets the button change before the work starts.
            try? await Task.sleep(for: pause)
            return .photosBrought(lost: await work.bringPhotos(opened))
        case .restore(let backup): do { return .restored(try work.restore(backup)) } catch { return .notRestored(error.localizedDescription) }
        }
    }
}
