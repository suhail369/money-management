import Foundation
import MoneyCore
import Observation

/// An import from Money Manager, from choosing the file to having it in the app.
public enum ImportFlow: StateMachine, Equatable, Sendable {
    /// What is in the file, and what importing it would do.
    public struct Preview: Equatable, Sendable {
        public internal(set) var match: ImportMatch
        public internal(set) var changes: ImportChanges
    }

    /// `problem` says why the last file couldn't be used.
    case choosing(problem: String? = nil)
    case reading
    /// `problem` says why saving failed. Nothing was changed then.
    case preview(Preview, problem: String? = nil)
    case saving(Preview)
    /// Nothing to undo when there was nothing new.
    case done(Preview, Undo?)

    public enum Event: Equatable, Sendable {
        case fileChosen(URL), fileRefused(String)
        case wasRead(Preview), notRead(String)
        case previewChanged(Preview)
        case confirmed
        case saved(Undo), notSaved(String)
    }

    public enum Effect: Equatable, Sendable { case read(URL), save(ImportChanges) }

    public mutating func take(_ event: Event) -> Effect? {
        switch (self, event) {
        case (.choosing, .fileChosen(let file)):
            self = .reading
            return .read(file)
        case (.choosing, .fileRefused(let problem)), (.reading, .notRead(let problem)): self = .choosing(problem: problem)
        case (.reading, .wasRead(let preview)), (.preview, .previewChanged(let preview)): self = .preview(preview)
        case (.preview(let preview, _), .confirmed):
            guard !preview.changes.isEmpty else {
                self = .done(preview, nil)
                return nil
            }
            self = .saving(preview)
            return .save(preview.changes)
        case (.saving(let preview), .saved(let undo)): self = .done(preview, undo)
        case (.saving(let preview), .notSaved(let problem)): self = .preview(preview, problem: problem)
        default: break
        }
        return nil
    }

    /// Stays until the page is gone.
    public var preview: Preview? {
        switch self {
        case .choosing, .reading: nil
        case .preview(let preview, _), .saving(let preview), .done(let preview, _): preview
        }
    }
}

/// Does what an import asks for: reads the file and saves what is in it.
@MainActor @Observable
public final class Importer {
    public private(set) var flow = ImportFlow.choosing()
    @ObservationIgnored private let store: MoneyStore
    @ObservationIgnored private let contents: @Sendable (URL) throws -> Data
    @ObservationIgnored private let pause: Duration

    public convenience init(store: MoneyStore) { self.init(store: store, contents: PickedFile.contents, pause: .milliseconds(50)) }

    init(store: MoneyStore, contents: @escaping @Sendable (URL) throws -> Data, pause: Duration) { (self.store, self.contents, self.pause) = (store, contents, pause) }

    /// Returns when everything this led to is done.
    public func send(_ event: ImportFlow.Event) async {
        var event = event
        while let effect = flow.take(event) { event = await answer(to: effect) }
    }

    /// Where the accounts in the file go. Every change decides again what the import does.
    public var places: [ImportMatch.OldAccount] {
        get { flow.preview?.match.accounts ?? [] }
        set {
            guard var match = flow.preview?.match else { return }
            match.accounts = newValue
            let changes = match.changes(to: store.ledger, categories: store.categories, today: store.today, newID: store.newID)
            _ = flow.take(.previewChanged(ImportFlow.Preview(match: match, changes: changes)))
        }
    }

    private func answer(to effect: ImportFlow.Effect) async -> ImportFlow.Event {
        do {
            switch effect {
            case .read(let file):
                // Thousands of entries take a moment, so this is done in the background.
                let (contents, ledger, categories) = (contents, store.ledger, store.categories)
                let match = try await Task.detached(priority: .userInitiated) { ImportMatch(file: try MoneyManagerFile(data: contents(file)), ledger: ledger, categories: categories) }.value
                return .wasRead(ImportFlow.Preview(match: match, changes: match.changes(to: ledger, categories: categories, today: store.today, newID: store.newID)))
            case .save(let changes):
                // Lets the button change before the work starts.
                try? await Task.sleep(for: pause)
                return .saved(try store.apply(changes))
            }
        } catch {
            return switch effect {
            case .read: .notRead(error.localizedDescription)
            case .save: .notSaved(error.localizedDescription)
            }
        }
    }
}
