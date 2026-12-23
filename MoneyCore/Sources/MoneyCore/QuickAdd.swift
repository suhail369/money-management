import Foundation

/// Something the user starred, to add it again. A copy, so changing the entry it came from doesn't change it.
public struct Star: Identifiable, Hashable, Sendable {
    public var id: UUID
    /// The order they are shown in.
    public var addedAt: Date
    public var entry: EntryTemplate

    public init(id: UUID = UUID(), addedAt: Date, entry: EntryTemplate) {
        self.id = id
        self.addedAt = addedAt
        self.entry = entry
    }
}
