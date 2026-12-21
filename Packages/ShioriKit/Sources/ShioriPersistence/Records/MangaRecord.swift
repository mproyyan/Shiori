import Foundation
import GRDB
import ShioriCore

/// GRDB persistence record mapped to the `manga` table.
struct MangaRecord: Codable, Sendable, FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "manga"

    var id: Int64?
    var sourceID: String
    var url: String
    var title: String
    var altTitlesJSON: String
    var author: String?
    var artist: String?
    var description: String?
    var genresJSON: String
    var status: Int
    var thumbnailURL: String?
    var isFavorite: Bool
    var dateAdded: Double?
    var lastUpdated: Double?
    var lastViewedAt: Double?
    var readingModeOverride: Int?
    var updateStrategy: Int
    var viewerFlags: Int

    enum CodingKeys: String, CodingKey {
        case id
        case sourceID = "source_id"
        case url
        case title
        case altTitlesJSON = "alt_titles_json"
        case author
        case artist
        case description
        case genresJSON = "genres_json"
        case status
        case thumbnailURL = "thumbnail_url"
        case isFavorite = "is_favorite"
        case dateAdded = "date_added"
        case lastUpdated = "last_updated"
        case lastViewedAt = "last_viewed_at"
        case readingModeOverride = "reading_mode_override"
        case updateStrategy = "update_strategy"
        case viewerFlags = "viewer_flags"
    }

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }

    init(domain: Manga) {
        self.id = domain.id
        self.sourceID = domain.sourceID
        self.url = domain.url
        self.title = domain.title
        self.altTitlesJSON = Self.encodeStringArray(domain.altTitles)
        self.author = domain.author
        self.artist = domain.artist
        self.description = domain.description
        self.genresJSON = Self.encodeStringArray(domain.genres)
        self.status = domain.status.rawValue
        self.thumbnailURL = domain.thumbnailURL
        self.isFavorite = domain.isFavorite
        self.dateAdded = domain.dateAdded?.timeIntervalSince1970
        self.lastUpdated = domain.lastUpdated?.timeIntervalSince1970
        self.lastViewedAt = domain.lastViewedAt?.timeIntervalSince1970
        self.readingModeOverride = domain.readingModeOverride?.rawValue
        self.updateStrategy = domain.updateStrategy.rawValue
        self.viewerFlags = domain.viewerFlags
    }

    func toDomain() -> Manga {
        Manga(
            id: id,
            sourceID: sourceID,
            url: url,
            title: title,
            altTitles: Self.decodeStringArray(altTitlesJSON),
            author: author,
            artist: artist,
            description: description,
            genres: Self.decodeStringArray(genresJSON),
            status: MangaStatus(rawValue: status) ?? .unknown,
            thumbnailURL: thumbnailURL,
            isFavorite: isFavorite,
            dateAdded: dateAdded.map(Date.init(timeIntervalSince1970:)),
            lastUpdated: lastUpdated.map(Date.init(timeIntervalSince1970:)),
            lastViewedAt: lastViewedAt.map(Date.init(timeIntervalSince1970:)),
            readingModeOverride: readingModeOverride.flatMap(ReadingMode.init(rawValue:)),
            updateStrategy: UpdateStrategy(rawValue: updateStrategy) ?? .alwaysUpdate,
            viewerFlags: viewerFlags
        )
    }

    static func encodeStringArray(_ values: [String]) -> String {
        guard let data = try? JSONEncoder().encode(values),
              let string = String(data: data, encoding: .utf8) else {
            return "[]"
        }
        return string
    }

    static func decodeStringArray(_ json: String) -> [String] {
        guard let data = json.data(using: .utf8),
              let values = try? JSONDecoder().decode([String].self, from: data) else {
            return []
        }
        return values
    }
}
