import Foundation
import MoneyCore

/// A backup that was read, and where its pictures are.
public struct OpenedBackup: Sendable {
    public let backup: Backup
    /// Pictures that weren't found anywhere yet.
    public internal(set) var missing: Set<UUID>
    public var photoCount: Int { backup.photoIDs.count }

    /// The file, when it has pictures inside.
    private let archive: Packing.Archive?
    private var folders: [PhotoFolder] = []

    init(_ file: Data) throws {
        backup = try Backup(data: file)
        archive = Packing.isZip(file) ? try? Packing.Archive(file) : nil
        missing = backup.photoIDs.subtracting((archive?.names ?? []).compactMap(Self.id))
    }

    /// Looks for the missing ones in a folder the user picked, either the one with the backups or the one with the pictures.
    public func looking(in folder: URL) async -> OpenedBackup {
        var result = self
        result.look(in: folder)
        return result
    }

    mutating func look(in folder: URL) {
        for folder in [PhotoFolder(nextToBackupsIn: folder), PhotoFolder(url: folder, picked: folder)] {
            let found = missing.intersection((try? folder.ids()) ?? [])
            guard !found.isEmpty else { continue }
            missing.subtract(found)
            folders.append(folder)
        }
    }

    /// Saves the pictures that aren't in `photos` yet, and returns how many couldn't be read.
    func save(to photos: PhotoStore, at date: Date) -> Int {
        backup.photoIDs.subtracting((try? photos.ids()) ?? []).count { id in
            // Keeps only one in memory at a time.
            autoreleasepool {
                guard let picture = (try? archive?.content(Self.name(id))) ?? folders.lazy.compactMap({ $0.picture(id) }).first else { return true }
                return (try? photos.add(picture, id: id, at: date)) == nil
            }
        }
    }

    // MARK: One file with the pictures inside

    static func write(_ backup: Backup, photos: PhotoStore, to file: URL) throws {
        let data = try backup.data()
        guard !backup.photoIDs.isEmpty else { return try data.write(to: file, options: .atomic) }
        try Data().write(to: file)
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        var zip = Packing.ZipWriter { try handle.write(contentsOf: $0) }
        try zip.add(Backup.nameInside, data)
        for id in backup.photoIDs {
            try autoreleasepool {
                if let picture = photos.data(id) { try zip.add(name(id), picture, isPacked: false) }
            }
        }
        try zip.finish()
    }

    private static func name(_ id: UUID) -> String { "photos/\(PhotoFolder.fileName(id))" }

    private static func id(_ name: String) -> UUID? { name.hasPrefix("photos/") ? PhotoFolder.id(String(name.dropFirst(7))) : nil }
}

/// The pictures next to the daily backups, each one once.
struct PhotoFolder: Sendable {
    let url: URL
    /// The folder the user picked, which gives access to this one.
    let picked: URL

    init(url: URL, picked: URL) { (self.url, self.picked) = (url, picked) }

    init(nextToBackupsIn folder: URL) { self.init(url: folder.appending(path: "MyMoney photos", directoryHint: .isDirectory), picked: folder) }

    static func fileName(_ id: UUID) -> String { "\(id.uuidString).heic" }

    /// Nil for a file this app didn't name.
    static func id(_ fileName: String) -> UUID? {
        guard fileName.hasSuffix(".heic"), let id = UUID(uuidString: String(fileName.dropLast(5))), Self.fileName(id) == fileName else { return nil }
        return id
    }

    func ids() throws -> Set<UUID> { try withAccess { Set(try Self.names(in: url).compactMap(Self.id)) } }

    func picture(_ id: UUID) -> Data? { withAccess { try? PickedFile.contents(of: url.appending(path: Self.fileName(id))) } }

    /// Adds those that aren't there yet. One that isn't on this iPhone either is left out.
    func add(_ ids: Set<UUID>, from photos: PhotoStore) throws {
        guard !ids.isEmpty else { return }
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        for id in ids.subtracting(try self.ids()) {
            try autoreleasepool {
                if let picture = photos.data(id) { try PickedFile.write(picture, to: url.appending(path: Self.fileName(id))) }
            }
        }
    }

    /// Removes pictures that no backup in the folder needs, under whatever name the user gave it. Throws when one can't be read.
    func removeUnused(keeping needed: Set<UUID>, backupsIn folder: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        var unused = try ids().subtracting(needed)
        // The newest first, because it probably needs what was deleted last.
        for name in try Self.names(in: folder).sorted(by: >) where name.hasSuffix(".\(Backup.fileExtension)") && !unused.isEmpty {
            let file = folder.appending(path: name)
            // One that is only in iCloud isn't downloaded for this.
            guard try file.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]).ubiquitousItemDownloadingStatus != .notDownloaded else { return }
            try autoreleasepool {
                let content = try PickedFile.contents(of: file), text = Packing.isGzip(content) ? try Packing.gunzip(content) : content
                // Much faster than reading the entries.
                unused = unused.filter { text.range(of: Data($0.uuidString.utf8)) == nil }
            }
        }
        for id in unused { try? FileManager.default.removeItem(at: url.appending(path: Self.fileName(id))) }
    }

    private func withAccess<T>(_ work: () throws -> T) rethrows -> T {
        let isOpen = picked.startAccessingSecurityScopedResource()
        defer { if isOpen { picked.stopAccessingSecurityScopedResource() } }
        return try work()
    }

    /// iCloud Drive can show a file that isn't downloaded as `.name.icloud`.
    private static func names(in folder: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path).map {
            $0.hasPrefix(".") && $0.hasSuffix(".icloud") ? String($0.dropFirst().dropLast(7)) : $0
        }
    }
}
