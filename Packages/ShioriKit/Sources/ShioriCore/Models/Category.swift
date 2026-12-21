import Foundation

/// User-defined category for organizing library manga.
public struct Category: Identifiable, Sendable, Equatable, Hashable, Codable {
    public let id: Int64?
    public var name: String
    public var sortOrder: Int
    public var flags: Int

    public init(
        id: Int64? = nil,
        name: String,
        sortOrder: Int = 0,
        flags: Int = 0
    ) {
        self.id = id
        self.name = name
        self.sortOrder = sortOrder
        self.flags = flags
    }
}
