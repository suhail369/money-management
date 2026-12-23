import CoreGraphics
import Foundation
import ImageIO
import SwiftData
import UniformTypeIdentifiers

public enum PhotoError: LocalizedError, Equatable {
    case unreadable

    public var errorDescription: String? { "This picture can't be read. Try another one." }
}

public enum Photo {
    /// Enough for the small print on a bill.
    static let longestSide = 2_000

    /// A smaller JPEG that is the right way up, without the place and other hidden details.
    public static func prepared(_ file: Data) throws -> Data {
        guard let image = image(file, upTo: longestSide), let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw PhotoError.unreadable }
        // A JPEG can't be see-through.
        let whole = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        context.fill(whole)
        context.draw(image, in: whole)
        let data = NSMutableData()
        guard let result = context.makeImage(), let file = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { throw PhotoError.unreadable }
        CGImageDestinationAddImage(file, result, [kCGImageDestinationLossyCompressionQuality: 0.7] as CFDictionary)
        guard CGImageDestinationFinalize(file) else { throw PhotoError.unreadable }
        return data as Data
    }

    /// The picture, no larger than this. Reading it this way takes far less memory than opening all of it.
    public static func image(_ file: Data, upTo longestSide: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(file as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: longestSide, kCGImageSourceShouldCacheImmediately: true,
        ] as CFDictionary)
    }
}

/// The pictures on this iPhone. Each use has its own context, so none stays in memory, and it can run in the background.
public struct PhotoStore: Sendable {
    let container: ModelContainer

    /// Nil when it isn't here, such as after restoring a backup without its photos.
    public func data(_ id: UUID) -> Data? {
        var request = FetchDescriptor<PhotoRecord>(predicate: #Predicate { $0.id == id })
        request.fetchLimit = 1
        return try? ModelContext(container).fetch(request).first?.picture
    }

    /// Saved at once, before the entry it goes on. If that is never saved, it goes when the app opens again.
    @discardableResult
    public func add(_ picture: Data, id: UUID = UUID(), at date: Date = Date()) throws -> UUID {
        let context = ModelContext(container)
        context.insert(PhotoRecord(id: id, addedAt: date, picture: picture))
        try context.save()
        return id
    }

    func ids(addedBefore date: Date = .distantFuture) throws -> Set<UUID> {
        var request = FetchDescriptor<PhotoRecord>(predicate: #Predicate { $0.addedAt < date })
        request.propertiesToFetch = [\.id]
        return Set(try ModelContext(container).fetch(request).map(\.id))
    }

    func remove(_ ids: Set<UUID>) throws {
        let context = ModelContext(container)
        for id in ids {
            for record in try context.fetch(FetchDescriptor<PhotoRecord>(predicate: #Predicate { $0.id == id })) { context.delete(record) }
        }
        try context.save()
    }
}
