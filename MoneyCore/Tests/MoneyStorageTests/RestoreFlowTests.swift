import Foundation
import MoneyCore
import Testing
@testable import MoneyStorage

@MainActor @Suite final class RestoreFlowTests {
    let clock = Clock(Day(2026, 12, 23)), trouble = Trouble(), root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let defaultsName = "test-\(UUID().uuidString)", store: MoneyStore, backups: Backups
    let bank = Account(name: "Main Bank", group: .bank), old = Account(name: "Old Bank", group: .bank)
    var file: URL { root.appending(path: "old.mymoneybackup") }

    init() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let container = try MoneyStore.container(at: nil)
        store = try MoneyStore(database: Database(container, commit: trouble.commit), photos: PhotoStore(container: container), now: { [clock] in clock.now }, newID: { UUID() })
        backups = Backups(store: store, folder: root, defaults: UserDefaults(suiteName: defaultsName)!)
        var backup = store.backup()
        backup.accounts = [old]
        try backup.data().write(to: file)
        try store.save(bank, figure: nil)
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
        UserDefaults.standard.removePersistentDomain(forName: defaultsName)
    }

    func work() -> Restorer.Work { Restorer.Work(open: backups.open, look: { await $0.looking(in: $1) }, bringPhotos: backups.bringPhotos, restore: backups.restore) }

    var names: [String] { store.ledger.accounts.map(\.name) }

    @Test func aBackupIsOpenedShownAndRestored() async throws {
        let restorer = Restorer(work(), pause: .zero)
        await restorer.send(.fileChosen(file))
        #expect(restorer.flow.opened?.backup.accounts == [old] && names == ["Main Bank"])
        await restorer.send(.confirmed)
        guard case .restored(_, lostPhotos: 0, let undo) = restorer.flow else { return #expect(Bool(false), "\(restorer.flow)") }
        #expect(names == ["Old Bank"])
        try store.send(undo)
        #expect(names == ["Main Bank"])
        // What the restore replaced is still kept too.
        #expect(try Backups.read(#require(backups.safetyCopy)).accounts == [bank])
    }

    @Test func aBrokenFileSaysWhy() async throws {
        try Data("photo".utf8).write(to: file)
        let restorer = Restorer(work(), pause: .zero)
        await restorer.send(.fileChosen(file))
        guard case .broken(let problem) = restorer.flow else { return #expect(Bool(false), "\(restorer.flow)") }
        #expect(!problem.isEmpty)
        await restorer.send(.confirmed)
        #expect(names == ["Main Bank"])
    }

    /// Its photos are still coming from iCloud.
    @Test func closingWhilePhotosComeReplacesNothing() async throws {
        let gate = Gate()
        var work = work()
        work.bringPhotos = { _ in
            await gate.pass()
            return 0
        }
        let restorer = Restorer(work, pause: .zero)
        await restorer.send(.fileChosen(file))
        let restoring = Task { await restorer.send(.confirmed) }
        try await Task.sleep(for: .milliseconds(20))
        guard case .bringingPhotos = restorer.flow else { return #expect(Bool(false), "\(restorer.flow)") }
        // Tapping again does nothing more.
        await restorer.send(.confirmed)
        restorer.close()
        gate.open()
        await restoring.value
        guard case .closed = restorer.flow else { return #expect(Bool(false), "\(restorer.flow)") }
        #expect(names == ["Main Bank"] && backups.safetyCopy == nil)
    }

    @Test func aFullDiskReplacesNothingAndCanBeTriedAgain() async throws {
        let restorer = Restorer(work(), pause: .zero)
        await restorer.send(.fileChosen(file))
        trouble.next = .full
        await restorer.send(.confirmed)
        guard case .found(_, problem: _?) = restorer.flow else { return #expect(Bool(false), "\(restorer.flow)") }
        #expect(names == ["Main Bank"])
        await restorer.send(.confirmed)
        #expect(names == ["Old Bank"])
    }

    /// It is the only way back to what an earlier restore replaced.
    @Test func aFailedRestoreKeepsTheEarlierCopy() async throws {
        let backup = try Backups.read(file)
        trouble.next = .full
        #expect(throws: Trouble.DiskFull.self) { try backups.restore(backup) }
        #expect(backups.safetyCopy == nil && !FileManager.default.fileExists(atPath: root.appending(path: "Before restore.mymoneybackup").path))
        try backups.restore(backup)
        #expect(try Backups.read(#require(backups.safetyCopy)).accounts == [bank])
        trouble.next = .full
        #expect(throws: Trouble.DiskFull.self) { try backups.restore(store.backup().emptied) }
        #expect(try Backups.read(#require(backups.safetyCopy)).accounts == [bank])
    }

    /// Whatever is tapped, and however late the answers come.
    @Test(arguments: 1...200 as ClosedRange<UInt64>) func itIsNeverStuckAndNeverRestoresAfterClosing(seed: UInt64) throws {
        let opened = try OpenedBackup(Data(contentsOf: file))
        var world = FlowWorld(RestoreFlow.choosing, seed: seed)
        world.live(40, taps: [.fileChosen(file), .confirmed, .confirmed, .folderChosen(root), .fileChosen(file), seed % 2 == 0 ? .closed : .confirmed]) { effect in
            switch effect {
            case .open: [.opened(opened), .notOpened("Bad")]
            case .look: [.looked(opened)]
            case .bringPhotos: [.photosBrought(lost: 0), .photosBrought(lost: 3)]
            case .restore: [.restored(Undo(.dayCame)), .notRestored("Full")]
            }
        } check: { before, event, world in
            let isBusy = switch world.flow { case .opening, .looking, .bringingPhotos, .restoring: true; default: false }
            if case .closed = world.flow {
                #expect(!world.waiting.contains { if case .restore = $0 { true } else { false } })
            } else {
                #expect(isBusy == !world.waiting.isEmpty && world.waiting.count <= 1)
            }
            if case .closed = before { #expect({ if case .closed = world.flow { true } else { false } }()) }
        }
    }
}

extension Backup {
    fileprivate var emptied: Backup { Backup(madeAt: madeAt) }
}
