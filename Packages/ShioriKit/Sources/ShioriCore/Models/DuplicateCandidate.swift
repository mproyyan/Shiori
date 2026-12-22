import Foundation

/// Candidate pair of potentially duplicate library manga entries.
public struct DuplicateCandidate: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let mangaA: Manga
    public let mangaB: Manga
    public let confidence: Double
    public let reason: String
    public let chapterCountA: Int
    public let chapterCountB: Int
    public let readCountA: Int
    public let readCountB: Int

    public init(
        id: String,
        mangaA: Manga,
        mangaB: Manga,
        confidence: Double,
        reason: String,
        chapterCountA: Int = 0,
        chapterCountB: Int = 0,
        readCountA: Int = 0,
        readCountB: Int = 0
    ) {
        self.id = id
        self.mangaA = mangaA
        self.mangaB = mangaB
        self.confidence = confidence
        self.reason = reason
        self.chapterCountA = chapterCountA
        self.chapterCountB = chapterCountB
        self.readCountA = readCountA
        self.readCountB = readCountB
    }
}
