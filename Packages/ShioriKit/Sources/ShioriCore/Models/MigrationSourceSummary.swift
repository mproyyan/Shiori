import Foundation

/// Aggregated summary of favorited manga grouped by source for the Browse → Migrate screen.
public struct MigrationSourceSummary: Identifiable, Sendable, Equatable, Hashable, Codable {
    public let id: String
    public let sourceName: String
    public let lang: String
    public let isEnabled: Bool
    public let isUnmapped: Bool
    public let mangaCount: Int

    public init(
        id: String,
        sourceName: String,
        lang: String,
        isEnabled: Bool,
        isUnmapped: Bool,
        mangaCount: Int
    ) {
        self.id = id
        self.sourceName = sourceName
        self.lang = lang
        self.isEnabled = isEnabled
        self.isUnmapped = isUnmapped
        self.mangaCount = mangaCount
    }
}
