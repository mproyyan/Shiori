import Foundation

/// Chapter metadata DTO returned by JS Extension API v1.0.
public struct RemoteChapterDTO: Sendable, Equatable, Hashable, Codable {
    public let url: String
    public let name: String
    public let chapterNumber: Double
    public let scanlator: String?
    /// ISO-8601 UTC timestamp string when provided by the source.
    public let dateUploaded: String?

    public init(
        url: String,
        name: String,
        chapterNumber: Double = -1.0,
        scanlator: String? = nil,
        dateUploaded: String? = nil
    ) {
        self.url = url
        self.name = name
        self.chapterNumber = chapterNumber
        self.scanlator = scanlator
        self.dateUploaded = dateUploaded
    }
}
