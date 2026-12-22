import Foundation
import GRDB
import ShioriCore
import ShioriExtensions
import ShioriPersistence

/// Smart Library Update engine refreshing favorited manga politely (max 1 per source, up to 3 sources concurrently).
public actor LibraryUpdater {
    public let databaseManager: DatabaseManager
    public let chapterRepository: any ChapterRepository
    public let clientRegistry: SourceClientRegistry
    private let maxConcurrentSources: Int

    public init(
        databaseManager: DatabaseManager,
        chapterRepository: any ChapterRepository,
        clientRegistry: SourceClientRegistry,
        maxConcurrentSources: Int = 3
    ) {
        self.databaseManager = databaseManager
        self.chapterRepository = chapterRepository
        self.clientRegistry = clientRegistry
        self.maxConcurrentSources = max(1, maxConcurrentSources)
    }

    public func candidateManga(for settings: SyncSettings) async throws -> [Manga] {
        try await databaseManager.writer.read { db in
            var sql = """
                SELECT m.*,
                       COALESCE(SUM(CASE WHEN c.is_read = 0 THEN 1 ELSE 0 END), 0) AS unread_count,
                       COALESCE(SUM(CASE WHEN c.is_read = 1 OR c.last_page_read > 0 THEN 1 ELSE 0 END), 0) AS started_count
                FROM manga m
                LEFT JOIN chapter c ON c.manga_id = m.id
                """
            var args: [DatabaseValueConvertible?] = []

            if !settings.updateCategoryIDs.isEmpty {
                let placeholders = Array(repeating: "?", count: settings.updateCategoryIDs.count).joined(separator: ",")
                sql += "\nJOIN manga_category mc ON mc.manga_id = m.id AND mc.category_id IN (\(placeholders))"
                args.append(contentsOf: settings.updateCategoryIDs)
            }

            sql += """
                \nWHERE m.is_favorite = 1
                  AND m.update_strategy = 0
                  AND m.source_id NOT IN ('local', 'fixture')
                """

            if settings.skipCompleted {
                sql += "\n  AND m.status NOT IN (?, ?)"
                args.append(MangaStatus.completed.rawValue)
                args.append(MangaStatus.publishingFinished.rawValue)
            }

            sql += "\nGROUP BY m.id"

            var having: [String] = []
            if settings.skipWithUnread {
                having.append("unread_count = 0")
            }
            if settings.skipNotStarted {
                having.append("started_count > 0")
            }
            if !having.isEmpty {
                sql += "\nHAVING " + having.joined(separator: " AND ")
            }

            sql += "\nORDER BY m.title COLLATE NOCASE ASC"

            let rows = try Row.fetchAll(db, sql: sql, arguments: StatementArguments(args))
            return rows.map { row in
                Manga(
                    id: row["id"],
                    sourceID: row["source_id"],
                    url: row["url"],
                    title: row["title"],
                    status: MangaStatus(rawValue: row["status"]) ?? .unknown,
                    thumbnailURL: row["thumbnail_url"],
                    isFavorite: row["is_favorite"]
                )
            }
        }
    }

    public func updateLibrary(
        settings: SyncSettings,
        onProgress: (@Sendable (LibraryUpdateProgress) -> Void)? = nil
    ) async -> LibraryUpdateSummary {
        guard let candidates = try? await candidateManga(for: settings), !candidates.isEmpty else {
            return LibraryUpdateSummary(updatedMangaCount: 0, newChaptersCount: 0, failedCount: 0, wasCancelled: false)
        }

        let grouped = Dictionary(grouping: candidates, by: \.sourceID)
        let sourceGroups = grouped.keys.sorted().compactMap { key in grouped[key] }
        let total = candidates.count

        var completed = 0
        var updatedCount = 0
        var newChaptersTotal = 0
        var failedCount = 0

        await withTaskGroup(of: [(title: String, newChapters: Int, failed: Bool)].self) { group in
            var iterator = sourceGroups.makeIterator()
            var running = 0

            func enqueueNext() -> Bool {
                guard !Task.isCancelled, let batch = iterator.next() else { return false }
                running += 1
                group.addTask { [chapterRepository, clientRegistry] in
                    var outcomes: [(String, Int, Bool)] = []
                    for manga in batch {
                        if Task.isCancelled { break }
                        guard let mangaID = manga.id else { continue }
                        do {
                            let client = try await clientRegistry.client(for: manga.sourceID)
                            let remote = try await client.getChapterList(mangaURL: manga.url)
                            let merge = try await chapterRepository.mergeRemoteChapters(mangaID: mangaID, chapters: remote)
                            outcomes.append((manga.title, merge.insertedCount, false))
                        } catch {
                            outcomes.append((manga.title, 0, true))
                        }
                    }
                    return outcomes
                }
                return true
            }

            while running < maxConcurrentSources, enqueueNext() {}

            for await batchOutcomes in group {
                running -= 1
                for outcome in batchOutcomes {
                    completed += 1
                    if outcome.failed {
                        failedCount += 1
                    } else {
                        updatedCount += 1
                        newChaptersTotal += outcome.newChapters
                    }
                    onProgress?(LibraryUpdateProgress(completed: completed, total: total, currentTitle: outcome.title))
                }
                if !Task.isCancelled {
                    _ = enqueueNext()
                }
            }
        }

        return LibraryUpdateSummary(
            updatedMangaCount: updatedCount,
            newChaptersCount: newChaptersTotal,
            failedCount: failedCount,
            wasCancelled: Task.isCancelled
        )
    }
}
