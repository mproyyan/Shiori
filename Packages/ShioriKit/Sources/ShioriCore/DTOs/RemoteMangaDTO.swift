import Foundation

/// Manga metadata DTO returned by JS Extension API v1.0.
public struct RemoteMangaDTO: Sendable, Equatable, Hashable, Codable {
    public let url: String
    public let title: String
    public let altTitles: [String]?
    public let author: String?
    public let artist: String?
    public let description: String?
    public let genres: [String]?
    public let status: RemoteMangaStatus?
    public let thumbnailURL: String?

    public init(
        url: String,
        title: String,
        altTitles: [String]? = nil,
        author: String? = nil,
        artist: String? = nil,
        description: String? = nil,
        genres: [String]? = nil,
        status: RemoteMangaStatus? = nil,
        thumbnailURL: String? = nil
    ) {
        self.url = url
        self.title = title
        self.altTitles = altTitles
        self.author = author
        self.artist = artist
        self.description = description
        self.genres = genres
        self.status = status
        self.thumbnailURL = thumbnailURL
    }

    private enum CodingKeys: String, CodingKey {
        case url
        case title
        case altTitles
        case author
        case artist
        case description
        case genres
        case status
        case thumbnailURL = "thumbnailUrl"
    }
}
