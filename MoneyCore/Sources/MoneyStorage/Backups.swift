import Foundation
import MoneyCore
import Observation

/// Keeps a daily backup in the folder the user picked, and brings back a backup without losing what it replaces.
@MainActor @Observable
public final class Backups {
    /// Nil while automatic backup is off.
    public private(set) var folderName: String? { didSet { defaults.set(folderName, forKey: Key.folderName) } }
    /// When the last automatic backup was saved.
    public private(set) var lastDate: Date? { didSet { defaults.set(lastDate, forKey: Key.lastDate) } }
    /// Why the last automatic backup failed.
    public private(set) var problem: String? { didSet { defaults.set(problem, forKey: Key.problem) } }
    public private(set) var isRunning = false
    /// What the last restore replaced.
    public private(set) var safetyCopy: URL?

    private enum Key { static let bookmark = "backup.folder", folderName = "backup.folderName", lastDate = "backup.lastDate", lastFile = "backup.lastFile", problem = "backup.problem" }

    private struct FolderGone: LocalizedError { var errorDescription: String? { "The backup folder is gone. Change the folder, or put it back and try again." } }

    private struct Saved: Sendable { let fileName, folderName: String, newBookmark: Data? }

    @ObservationIgnored private let store: MoneyStore
    @ObservationIgnored private let safetyFile: URL
    @ObservationIgnored private let defaults: UserDefaults
    /// The changes that were already saved by the last automatic backup.
    @ObservationIgnored private var savedChanges = 0
    /// Goes up when the folder changes, so a slow backup to the old one is ignored.
    @ObservationIgnored private var turn = 0
    /// Pictures that were needed when the app opened. What was deleted since can be brought back.
    @ObservationIgnored private let photosOnOpening: (ids: Set<UUID>, date: Date)

    /// `folder` is where the app keeps its own files.
    public init(store: MoneyStore, folder: URL, defaults: UserDefaults = .standard) {
        self.store = store
        self.defaults = defaults
        photosOnOpening = (store.photoIDs, store.date)
        safetyFile = folder.appending(path: "Before restore.\(Backup.fileExtension)")
        folderName = defaults.string(forKey: Key.folderName)
        lastDate = defaults.object(forKey: Key.lastDate) as? Date
        problem = defaults.string(forKey: Key.problem)
        safetyCopy = FileManager.default.fileExists(atPath: safetyFile.path) ? safetyFile : nil
    }

    // MARK: Automatic

    /// Uses this folder from now on, and saves the first backup there.
    public func choose(_ folder: URL) async {
        turnOff()
        let isOpen = folder.startAccessingSecurityScopedResource()
        defer { if isOpen { folder.stopAccessingSecurityScopedResource() } }
        do {
            defaults.set(try folder.bookmarkData(), forKey: Key.bookmark)
            folderName = folder.lastPathComponent
            await run()
        } catch {
            problem = error.localizedDescription
        }
    }

    /// Backups already saved stay in the folder.
    public func turnOff() {
        turn += 1
        isRunning = false
        for key in [Key.bookmark, Key.lastFile] { defaults.removeObject(forKey: key) }
        (folderName, lastDate, problem) = (nil, nil, nil)
    }

    /// Saves a backup if today has none yet, or something changed since. Call when the app opens and when it is left.
    public func run() async {
        guard !isRunning, isDue, let bookmark = defaults.data(forKey: Key.bookmark) else { return }
        isRunning = true
        let (turn, changes, today, last) = (turn, store.changes, store.today, defaults.string(forKey: Key.lastFile))
        let backup = store.backup()
        let result = await Task.detached(priority: .userInitiated) { Result { try Self.save(backup, bookmark: bookmark, on: today, replacing: last) } }.value
        guard turn == self.turn else { return }
        isRunning = false
        switch result {
        case .success(let saved):
            defaults.set(saved.fileName, forKey: Key.lastFile)
            if let new = saved.newBookmark { defaults.set(new, forKey: Key.bookmark) }
            (folderName, lastDate, problem, savedChanges) = (saved.folderName, backup.madeAt, nil, changes)
        case .failure(let error):
            problem = error.localizedDescription
        }
    }

    private var isDue: Bool {
        guard !store.isEmpty else { return false }
        return problem != nil || savedChanges != store.changes || lastDate.map { Day($0) } != store.today
    }

    private nonisolated static func save(_ backup: Backup, bookmark: Data, on day: Day, replacing last: String?) throws -> Saved {
        var isOld = false
        guard let folder = try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &isOld) else { throw FolderGone() }
        let isOpen = folder.startAccessingSecurityScopedResource()
        defer { if isOpen { folder.stopAccessingSecurityScopedResource() } }
        // A bookmark follows a deleted folder into the trash.
        guard !folder.pathComponents.contains(".Trash"), (try? folder.checkResourceIsReachable()) == true else { throw FolderGone() }
        let name = try BackupFolder(url: folder).save(backup.data(), on: day, replacing: last)
        return Saved(fileName: name, folderName: folder.lastPathComponent, newBookmark: isOld ? try? folder.bookmarkData() : nil)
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

    /// Reads and checks a backup file.
    public nonisolated static func read(_ file: URL) throws -> Backup { try Backup(data: PickedFile.contents(of: file)) }

    /// Replaces everything in the app. What was there is kept as `safetyCopy`.
    public func restore(_ backup: Backup) throws {
        if !store.isEmpty {
            try store.backup().data().write(to: safetyFile, options: .atomic)
            safetyCopy = safetyFile
        }
        try store.restore(backup)
        // Today's file holds what was just replaced, so the next backup gets its own.
        defaults.removeObject(forKey: Key.lastFile)
    }
}

/// A file the user picked in the Files app.
public enum PickedFile {
    /// Also reads one that iCloud Drive still has to download.
    public static func contents(of file: URL) throws -> Data {
        let isOpen = file.startAccessingSecurityScopedResource()
        defer { if isOpen { file.stopAccessingSecurityScopedResource() } }
        var coordination: NSError?
        var result = Result<Data, any Error>.success(Data())
        NSFileCoordinator().coordinate(readingItemAt: file, error: &coordination) { file in result = Result { try Data(contentsOf: file) } }
        if let coordination { throw coordination }
        return try result.get()
    }
}
