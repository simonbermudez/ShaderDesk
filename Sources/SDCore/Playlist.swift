import Foundation

/// An ordered collection of wallpapers that auto-advances.
public struct Playlist: Codable, Sendable, Identifiable, Equatable, Hashable {
    public var id: UUID
    public var name: String
    public var itemIDs: [UUID]
    public var shuffle: Bool
    /// Auto-advance cadence in minutes; nil = only manual / on-wake changes.
    public var intervalMinutes: Int?
    public var changeOnWake: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        itemIDs: [UUID] = [],
        shuffle: Bool = false,
        intervalMinutes: Int? = 30,
        changeOnWake: Bool = false
    ) {
        self.id = id
        self.name = name
        self.itemIDs = itemIDs
        self.shuffle = shuffle
        self.intervalMinutes = intervalMinutes
        self.changeOnWake = changeOnWake
    }
}

/// Runtime position within a playlist, persisted so relaunch resumes in place.
public struct PlaylistState: Codable, Sendable, Equatable {
    /// Play order (shuffled copy of itemIDs when shuffle is on).
    public var order: [UUID]
    public var position: Int
    public var lastAdvance: Date

    public init(order: [UUID], position: Int = 0, lastAdvance: Date = .now) {
        self.order = order
        self.position = position
        self.lastAdvance = lastAdvance
    }
}
