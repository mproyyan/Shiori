import Foundation

/// Core domain representation of a manga series.
public struct Manga: Identifiable, Sendable, Equatable, Hashable, Codable {
    public let id: Int64?
    public let sourceID: String
    public let url: String
    public var title: String
    public var altTitles: [String]
    public var author: String?
    public var artist: String?
    public var description: String?
    public var genres: [String]
    public var status: MangaStatus
    public var thumbnailURL: String?
    public var isFavorite: Bool
    public var dateAdded: Date?
    public var lastUpdated: Date?
    public var lastViewedAt: Date?
    public var readingModeOverride: ReadingMode?
    public var updateStrategy: UpdateStrategy
    public var viewerFlags: Int

    public init(
        id: Int64? = nil,
        sourceID: String,
        url: String,
        title: String,
        altTitles: [String] = [],
        author: String? = nil,
        artist: String? = nil,
        description: String? = nil,
        genres: [String] = [],
        status: MangaStatus = .unknown,
        thumbnailURL: String? = nil,
        isFavorite: Bool = false,
        dateAdded: Date? = nil,
        lastUpdated: Date? = nil,
        lastViewedAt: Date? = nil,
        readingModeOverride: ReadingMode? = nil,
        updateStrategy: UpdateStrategy = .alwaysUpdate,
        viewerFlags: Int = 0
    ) {
        self.id = id
        self.sourceID = sourceID
        self.url = url
        self.title = title
        self.altTitles = altTitles
        self.author = author
        self.artist = artist
        self.description = description
        self.genres = genres
        self.status = status
        self.thumbnailURL = thumbnailURL
        self.isFavorite = isFavorite
        self.dateAdded = dateAdded
        self.lastUpdated = lastUpdated
        self.lastViewedAt = lastViewedAt
        self.readingModeOverride = readingModeOverride
        self.updateStrategy = updateStrategy
        self.viewerFlags = viewerFlags
    }
}
