import Foundation
import MoneyCore
import Testing
@testable import MoneyStorage

@MainActor @Suite struct ImportFlowTests {
    let clock = Clock(Day(2026, 12, 23)), trouble = Trouble(), file = URL(filePath: "/export.xlsx")
    nonisolated static let bytes = try! ImportStoreTests.data()

    func makeStore() throws -> MoneyStore {
        let container = try MoneyStore.container(at: nil)
        return try MoneyStore(database: Database(container, commit: trouble.commit), photos: PhotoStore(container: container), now: { [clock] in clock.now }, newID: { UUID() })
    }

    func importer(_ store: MoneyStore, _ contents: @escaping @Sendable (URL) throws -> Data = { _ in bytes }) -> Importer { Importer(store: store, contents: contents, pause: .zero) }

    @Test func aFileIsReadShownAndSaved() async throws {
        let store = try makeStore(), importer = importer(store)
        #expect(importer.flow == .choosing())
        await importer.send(.fileChosen(file))
        let preview = try #require(importer.flow.preview)
        #expect(importer.flow == .preview(preview) && preview.changes.added == 6 && store.isEmpty)
        await importer.send(.confirmed)
        guard case .done(preview, let undo?) = importer.flow else { return #expect(Bool(false), "\(importer.flow)") }
        #expect(store.importedCount == 5)
        try store.send(undo)
        #expect(store.isEmpty)
    }

    @Test func aBadFileCanBeFollowedByAGoodOne() async throws {
        let store = try makeStore(), importer = importer(store) { if $0.lastPathComponent == "photo.xlsx" { Data("photo".utf8) } else { Self.bytes } }
        await importer.send(.fileChosen(URL(filePath: "/photo.xlsx")))
        #expect(importer.flow == .choosing(problem: ImportError.notExcel.localizedDescription))
        await importer.send(.fileChosen(file))
        #expect(importer.flow.preview != nil)
    }

    @Test func aFullDiskKeepsThePreviewToTryAgain() async throws {
        let store = try makeStore(), importer = importer(store)
        await importer.send(.fileChosen(file))
        let preview = try #require(importer.flow.preview)
        trouble.next = .full
        await importer.send(.confirmed)
        #expect(importer.flow == .preview(preview, problem: Trouble.DiskFull().localizedDescription) && store.isEmpty)
        await importer.send(.confirmed)
        #expect(store.importedCount == 5)
    }

    @Test func nothingNewNeedsNoUndo() async throws {
        let store = try makeStore()
        for isFirst in [true, false] {
            let importer = importer(store), changes = store.changes
            await importer.send(.fileChosen(file))
            await importer.send(.confirmed)
            guard case .done(_, let undo) = importer.flow else { return #expect(Bool(false), "\(importer.flow)") }
            #expect((undo != nil) == isFirst && (store.changes > changes) == isFirst)
        }
    }

    @Test func changingAnAccountDecidesAgain() async throws {
        let store = try makeStore(), importer = importer(store)
        await importer.send(.fileChosen(file))
        let place = try #require(importer.places.firstIndex { $0.name == "Main Bank" })
        importer.places[place].place = .new(.savings, .family)
        await importer.send(.confirmed)
        let bank = try #require(store.ledger.accounts.first { $0.name == "Main Bank" })
        #expect(bank.group == .savings && bank.owner == .family)
        // Too late now.
        importer.places = []
        #expect(!importer.places.isEmpty)
    }

    @Test func removingTheImportCanBeUndone() async throws {
        let store = try makeStore(), importer = importer(store)
        await importer.send(.fileChosen(file))
        await importer.send(.confirmed)
        let before = store.state, undo = try store.removeImported()
        #expect(store.importedCount == 0)
        try store.send(undo)
        #expect(store.state == before)
    }

    /// Whatever is tapped, and however late the answers come.
    @Test(arguments: 1...200 as ClosedRange<UInt64>) func itIsNeverStuckAndNeverSavesTwice(seed: UInt64) throws {
        let store = try makeStore(), match = ImportMatch(file: try MoneyManagerFile(data: Self.bytes), ledger: store.ledger, categories: store.categories)
        let preview = ImportFlow.Preview(match: match, changes: match.changes(to: store.ledger, categories: store.categories, today: store.today))
        var world = FlowWorld(ImportFlow.choosing(), seed: seed)
        world.live(40, taps: [.fileChosen(file), .fileRefused("No"), .previewChanged(preview), .confirmed]) { effect in
            switch effect {
            case .read: [.wasRead(preview), .notRead("Bad")]
            case .save: [.saved(Undo(.importRemoved)), .notSaved("Full")]
            }
        } check: { before, event, world in
            let isBusy = switch world.flow { case .reading, .saving: true; default: false }
            #expect(isBusy == !world.waiting.isEmpty && world.waiting.count <= 1)
            if case .done = before { #expect(world.flow == before) }
        }
    }
}
