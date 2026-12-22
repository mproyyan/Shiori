import Foundation

/// Non-secret user preferences controlling download concurrency, resume, and cleanup behavior.
public struct DownloadSettings: Sendable, Equatable, Codable {
    public var maxConcurrentChapters: Int
    public var maxConcurrentPagesPerChapter: Int
    public var autoResumeOnLaunch: Bool
    public var autoDeleteAfterRead: AutoDeleteAfterReadPolicy

    public init(
        maxConcurrentChapters: Int = 2,
        maxConcurrentPagesPerChapter: Int = 3,
        autoResumeOnLaunch: Bool = false,
        autoDeleteAfterRead: AutoDeleteAfterReadPolicy = .disabled
    ) {
        self.maxConcurrentChapters = min(3, max(1, maxConcurrentChapters))
        self.maxConcurrentPagesPerChapter = min(6, max(1, maxConcurrentPagesPerChapter))
        self.autoResumeOnLaunch = autoResumeOnLaunch
        self.autoDeleteAfterRead = autoDeleteAfterRead
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let chapters = try container.decodeIfPresent(Int.self, forKey: .maxConcurrentChapters) ?? 2
        let pages = try container.decodeIfPresent(Int.self, forKey: .maxConcurrentPagesPerChapter) ?? 3
        self.maxConcurrentChapters = min(3, max(1, chapters))
        self.maxConcurrentPagesPerChapter = min(6, max(1, pages))
        self.autoResumeOnLaunch = try container.decodeIfPresent(Bool.self, forKey: .autoResumeOnLaunch) ?? false
        self.autoDeleteAfterRead = try container.decodeIfPresent(AutoDeleteAfterReadPolicy.self, forKey: .autoDeleteAfterRead) ?? .disabled
    }
}
