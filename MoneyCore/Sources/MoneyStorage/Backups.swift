import Foundation
import MoneyCore
import Observation

/// Keeps a daily backup in the folder the user picked, and brings back a backup without losing what it replaces.
@MainActor @Observable
public final class Backups {
    /// Nil while automatic backup is off.
    public var folderName: String? { flow.folder?.name }
    /// When the last automatic backup was saved.
    public var lastDate: Date? { flow.lastDate }
    /// Why the last automatic backup failed.
    public var problem: String? { flow.problem }
    public var isRunning: Bool { flow.isRunning }
    /// What the last restore replaced.
    public private(set) var safetyCopy: URL?

    private var flow: BackupFlow { didSet { if flow != oldValue { remember() } } }

    private enum Key {
        static let bookmark = "backup.folder", folderName = "backup.folderName", lastDate = "backup.lastDate", lastFile = "backup.lastFile", problem = "backup.problem",
                   isUnfinished = "backup.isUnfinished"
    }

    private struct FolderGone: LocalizedError { var errorDescription: String? { "The backup folder is gone. Change the folder, or put it back and try again." } }

    @ObservationIgnored private let store: MoneyStore
    @ObservationIgnored private let safetyFile: URL
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let disk: Disk
    /// Saves what is asked for, one after the other.
    @ObservationIgnored private var saving: Task<Void, Never>?
    /// Pictures that were needed when the app opened. What was deleted since can be brought back.
    @ObservationIgnored private let photosOnOpening: (ids: Set<UUID>, date: Date)

    /// `folder` is where the app keeps its own files.
    public convenience init(store: MoneyStore, folder: URL, defaults: UserDefaults = .standard) {
        self.init(store: store, folder: folder, defaults: defaults, disk: Disk())
    }

    init(store: MoneyStore, folder: URL, defaults: UserDefaults, disk: Disk) {
        (self.store, self.defaults, self.disk) = (store, defaults, disk)
        photosOnOpening = (store.photoIDs, store.date)
        safetyFile = folder.appending(path: "Before restore.\(Backup.fileExtension)")
        flow = BackupFlow(folder: defaults.data(forKey: Key.bookmark).map { BackupFlow.Folder(bookmark: $0, name: defaults.string(forKey: Key.folderName) ?? "") },
                          lastDate: defaults.object(forKey: Key.lastDate) as? Date, lastFile: defaults.string(forKey: Key.lastFile),
                          problem: defaults.string(forKey: Key.problem), isUnfinished: defaults.bool(forKey: Key.isUnfinished))
        safetyCopy = FileManager.default.fileExists(atPath: safetyFile.path) ? safetyFile : nil
    }

    // MARK: Automatic

    /// Uses this folder from now on, and saves the first backup there.
    public func choose(_ folder: URL) async {
        let isOpen = folder.startAccessingSecurityScopedResource()
        defer { if isOpen { folder.stopAccessingSecurityScopedResource() } }
        do { await send(.folderChosen(try folder.bookmarkData(), name: folder.lastPathComponent, need)) } catch { await send(.folderRefused(error.localizedDescription)) }
    }

    /// Backups already saved stay in the folder.
    public func turnOff() { _ = flow.take(.turnedOff) }

    /// Saves a backup if today has none yet, or something changed since. Call when the app opens and when it is left.
    /// Returns when everything is saved, also when another one was being saved already.
    public func run() async { await send(.asked(need)) }

    private var need: BackupFlow.Need { BackupFlow.Need(changes: store.changes, day: store.today, isEmpty: store.isEmpty) }

    private func send(_ event: BackupFlow.Event) async {
        if let first = flow.take(event) {
            saving = Task {
                var next: BackupFlow.Effect? = first
                while case .save(let job) = next { next = flow.take(await save(job)) }
            }
        }
        await saving?.value
    }

    private func save(_ job: BackupFlow.Job) async -> BackupFlow.Event {
        let (backup, photos, disk) = (store.backup(), store.photos, disk)
        let result = await Task.detached(priority: .userInitiated) { Result { try Self.save(backup, photos, bookmark: job.bookmark, on: job.day, replacing: job.replacing, disk) } }.value
        return switch result {
        case .success(let saved): .saved(saved, madeAt: backup.madeAt, need)
        case .failure(let error): .notSaved(error.localizedDescription, need)
        }
    }

    /// For the next time the app is opened.
    private func remember() {
        let kept: [String: Any?] = [Key.bookmark: flow.folder?.bookmark, Key.folderName: flow.folder?.name, Key.lastDate: flow.lastDate, Key.lastFile: flow.lastFile,
                                    Key.problem: flow.problem, Key.isUnfinished: flow.isUnfinished ? true : nil]
        for (key, value) in kept { if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) } }
    }

    private nonisolated static func save(_ backup: Backup, _ photos: PhotoStore, bookmark: Data, on day: Day, replacing last: String?, _ disk: Disk) throws -> BackupFlow.Saved {
        try inFolder(bookmark) { folder, isOld in
            // The entries first. They matter most, and a problem with a picture mustn't stop them.
            let name = try BackupFolder(url: folder, disk: disk).save(backup.data(), on: day, replacing: last), pictures = PhotoFolder(nextToBackupsIn: folder)
            var photoProblem: String?
            do {
                try pictures.add(backup.photoIDs, from: photos)
                // Once a day is enough, because it reads the other backups.
                if name != last { try? pictures.removeUnused(keeping: backup.photoIDs, backupsIn: folder) }
            } catch {
                photoProblem = "The photos aren't in the backup yet. \(error.localizedDescription)"
            }
            return BackupFlow.Saved(fileName: name, folderName: folder.lastPathComponent, newBookmark: isOld ? try? folder.bookmarkData() : nil, photoProblem: photoProblem)
        }
    }

    private nonisolated static func inFolder<T>(_ bookmark: Data, _ work: (_ folder: URL, _ isOld: Bool) throws -> T) throws -> T {
        var isOld = false
        guard let folder = try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &isOld) else { throw FolderGone() }
        let isOpen = folder.startAccessingSecurityScopedResource()
        defer { if isOpen { folder.stopAccessingSecurityScopedResource() } }
        // A bookmark follows a deleted folder into the trash.
        guard !folder.pathComponents.contains(".Trash"), (try? folder.checkResourceIsReachable()) == true else { throw FolderGone() }
        return try work(folder, isOld)
    }

    // MARK: Photos

    /// Takes out pictures nothing needs any more: from deleted entries, and from forms that were closed. Call once when the app opens.
    public func removeUnusedPhotos() async {
        let (photos, safetyFile, opening) = (store.photos, safetyCopy, photosOnOpening), used = opening.ids.union(store.photoIDs)
        await Task.detached(priority: .utility) {
            guard var unused = try? photos.ids(addedBefore: opening.date).subtracting(used), !unused.isEmpty else { return }
            if let safetyFile {
                // Better a picture too many than one that is missed.
                guard let copy = try? Self.read(safetyFile) else { return }
                unused.subtract(copy.photoIDs)
            }
            try? photos.remove(unused)
        }.value
    }

    // MARK: Restoring

    /// Reads and checks a backup file, and looks for its pictures: in the file, on this iPhone, and in the backup folder.
    public func open(_ file: URL) async throws -> OpenedBackup {
        let (photos, bookmark) = (store.photos, flow.folder?.bookmark)
        return try await Task.detached(priority: .userInitiated) {
            var opened = try OpenedBackup(PickedFile.copy(of: file))
            if !opened.missing.isEmpty { opened.missing.subtract(try photos.ids()) }
            if !opened.missing.isEmpty, let bookmark { try? Self.inFolder(bookmark) { folder, _ in opened.look(in: folder) } }
            return opened
        }.value
    }

    /// Saves the pictures of a backup that aren't on this iPhone yet. Returns how many of them couldn't be read.
    /// Call before restoring. If that never happens, they go when the app opens again.
    public func bringPhotos(of opened: OpenedBackup) async -> Int {
        let (photos, date) = (store.photos, store.date)
        return await Task.detached(priority: .userInitiated) { opened.save(to: photos, at: date) }.value
    }

    /// One file with everything, the pictures too. Without any it is the same as a daily one.
    public nonisolated static func write(_ backup: Backup, photos: PhotoStore, to file: URL) throws {
        try OpenedBackup.write(backup, photos: photos, to: file)
        // A file that can't be restored must not look like one.
        guard try read(file) == backup else { throw BackupError.damaged }
    }

    /// Reads and checks a backup file.
    public nonisolated static func read(_ file: URL) throws -> Backup { try Backup(data: PickedFile.contents(of: file)) }

    /// Replaces everything in the app. What was there is kept as `safetyCopy`, also after the result took it back.
    @discardableResult
    public func restore(_ backup: Backup) throws -> Undo {
        let isEmpty = store.isEmpty, earlier = isEmpty ? nil : try? Data(contentsOf: safetyFile)
        if !isEmpty { try store.backup().data().write(to: safetyFile, options: .atomic) }
        let undo: Undo
        do { undo = try store.restore(backup) } catch {
            // Nothing was replaced, so the copy of an earlier restore is still the one to keep.
            if let earlier { try? earlier.write(to: safetyFile, options: .atomic) } else if !isEmpty { try? FileManager.default.removeItem(at: safetyFile) }
            throw error
        }
        if !isEmpty { safetyCopy = safetyFile }
        // Today's file holds what was just replaced, so the next backup gets its own.
        _ = flow.take(.restored(changes: store.changes))
        return undo
    }
}

/// How a backup is written and read. Tests use one that is full, slow or stops halfway.
struct Disk: Sendable {
    var write: @Sendable (Data, URL) throws -> Void = { try PickedFile.write($0, to: $1) }
    var read: @Sendable (URL) throws -> Data = { try PickedFile.contents(of: $0) }
}

/// A file in a folder of the user, such as one from the Files app. Waits for iCloud Drive or another app that is using it.
public enum PickedFile {
    /// Also reads one that iCloud Drive still has to download.
    public static func contents(of file: URL) throws -> Data { try reading(file) { try Data(contentsOf: $0) } }

    /// The same for one that can be very large. It reads each part when it is needed, from a copy that iCloud Drive can't take away meanwhile.
    static func copy(of file: URL) throws -> Data {
        try reading(file) { file in
            let copy = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            // The contents stay until they are no longer used.
            defer { try? FileManager.default.removeItem(at: copy) }
            try FileManager.default.copyItem(at: file, to: copy)
            return try Data(contentsOf: copy, options: .alwaysMapped)
        }
    }

    static func write(_ data: Data, to file: URL) throws {
        var coordination: NSError?
        var result = Result<Void, any Error>.success(())
        NSFileCoordinator().coordinate(writingItemAt: file, options: .forReplacing, error: &coordination) { file in
            result = Result { try data.write(to: file, options: .atomic) }
        }
        if let coordination { throw coordination }
        try result.get()
    }

    private static func reading(_ file: URL, _ read: (URL) throws -> Data) throws -> Data {
        let isOpen = file.startAccessingSecurityScopedResource()
        defer { if isOpen { file.stopAccessingSecurityScopedResource() } }
        var coordination: NSError?
        var result = Result<Data, any Error>.success(Data())
        NSFileCoordinator().coordinate(readingItemAt: file, error: &coordination) { file in result = Result { try read(file) } }
        if let coordination { throw coordination }
        return try result.get()
    }
}
