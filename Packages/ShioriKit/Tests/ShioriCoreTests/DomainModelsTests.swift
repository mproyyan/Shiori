import Foundation
import Testing
@testable import ShioriCore

@Suite("Core Domain Models")
struct DomainModelsTests {
    private let encoder: JSONEncoder = {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        return enc
    }()

    private let decoder: JSONDecoder = {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return dec
    }()

    @Test("Manga defaults and Codable round-trip")
    func mangaRoundTrip() throws {
        let timestamp = Date(timeIntervalSince1970: 1_765_000_000)
        let manga = Manga(
            id: 42,
            sourceID: "en.example_source",
            url: "/series/test",
            title: "Test Series",
            altTitles: ["Alt Title"],
            author: "Author Name",
            artist: "Artist Name",
            description: "Synopsis text",
            genres: ["Action", "Drama"],
            status: .ongoing,
            thumbnailURL: "https://example.org/cover.jpg",
            isFavorite: true,
            dateAdded: timestamp,
            lastUpdated: timestamp,
            lastViewedAt: timestamp,
            readingModeOverride: .webtoon,
            updateStrategy: .onlyFetchOnce,
            viewerFlags: 3
        )

        let data = try encoder.encode(manga)
        let decoded = try decoder.decode(Manga.self, from: data)
        #expect(decoded == manga)
        #expect(decoded.id == 42)
        #expect(decoded.hashValue == manga.hashValue)
    }

    @Test("Chapter defaults to -1.0 chapterNumber (Mihon convention)")
    func chapterDefaultsAndRoundTrip() throws {
        let fetched = Date(timeIntervalSince1970: 1_765_100_000)
        let chapter = Chapter(
            id: 100,
            mangaID: 42,
            url: "/series/test/extra",
            name: "Extra Side Story",
            dateFetched: fetched
        )

        #expect(chapter.chapterNumber == -1.0)
        #expect(chapter.isRead == false)
        #expect(chapter.isBookmarked == false)
        #expect(chapter.lastPageRead == 0)
        #expect(chapter.isDownloaded == false)
        #expect(chapter.downloadBytes == 0)

        let decoded = try decoder.decode(Chapter.self, from: encoder.encode(chapter))
        #expect(decoded == chapter)
    }

    @Test("Page uses index as Identifiable id")
    func pageIdentityAndRoundTrip() throws {
        let page = Page(
            index: 7,
            imageURL: "https://cdn.example.org/7.jpg",
            pageURL: "/read/7",
            headers: ["Referer": "https://example.org/"]
        )

        #expect(page.id == 7)
        let decoded = try decoder.decode(Page.self, from: encoder.encode(page))
        #expect(decoded == page)
    }

    @Test("Category, ReadingHistory, and MangaSource round-trip")
    func supportingEntitiesRoundTrip() throws {
        let now = Date(timeIntervalSince1970: 1_765_200_000)
        let category = ShioriCore.Category(id: 1, name: "Reading", sortOrder: 0, flags: 1)
        let history = ReadingHistory(id: 9, mangaID: 42, chapterID: 100, lastReadAt: now, sessionDurationSeconds: 180)
        let source = MangaSource(
            id: "local",
            name: "Local Source",
            lang: "all",
            baseURL: nil,
            isNSFW: false,
            supportsLatest: false,
            versionName: "1.0.0",
            versionCode: 10_000,
            isEnabled: true,
            isPinned: true
        )

        #expect(try decoder.decode(ShioriCore.Category.self, from: encoder.encode(category)) == category)
        #expect(try decoder.decode(ReadingHistory.self, from: encoder.encode(history)) == history)
        #expect(try decoder.decode(MangaSource.self, from: encoder.encode(source)) == source)
    }

    @Test("LibraryQuery, ChapterFilter, ChapterMergeResult, and HistoryEntry round-trip")
    func queryAndProjectionModels() throws {
        let query = LibraryQuery(
            searchText: "frieren",
            categoryID: 2,
            filters: [.unread, .downloadedOnly],
            sortOption: .lastRead,
            sortDirection: .descending
        )
        let summary = LibraryMangaSummary(
            id: 42,
            title: "Frieren",
            sourceID: "en.example_source",
            status: .ongoing,
            totalChapters: 120,
            unreadCount: 5,
            downloadedCount: 10
        )
        let chapterFilter = ChapterFilter(showRead: false, showUnread: true, bookmarkedOnly: true, downloadedOnly: true)
        let mergeResult = ChapterMergeResult(insertedCount: 3, updatedCount: 10, retainedMissingCount: 1)
        let historyEntry = HistoryEntry(
            id: 1,
            mangaID: 42,
            mangaTitle: "Frieren",
            chapterID: 100,
            chapterName: "Ch. 120",
            chapterNumber: 120.0,
            lastReadAt: Date(timeIntervalSince1970: 1_765_300_000)
        )

        #expect(try decoder.decode(LibraryQuery.self, from: encoder.encode(query)) == query)
        #expect(try decoder.decode(LibraryMangaSummary.self, from: encoder.encode(summary)) == summary)
        #expect(try decoder.decode(ChapterFilter.self, from: encoder.encode(chapterFilter)) == chapterFilter)
        #expect(try decoder.decode(ChapterMergeResult.self, from: encoder.encode(mergeResult)) == mergeResult)
        #expect(try decoder.decode(HistoryEntry.self, from: encoder.encode(historyEntry)) == historyEntry)
    }

    @Test("Enum raw values remain stable for persistence")
    func enumRawValues() {
        #expect(MangaStatus.unknown.rawValue == 0)
        #expect(MangaStatus.ongoing.rawValue == 1)
        #expect(MangaStatus.onHiatus.rawValue == 6)
        #expect(ReadingMode.rightToLeft.rawValue == 0)
        #expect(ReadingMode.webtoon.rawValue == 3)
        #expect(DownloadState.queued.rawValue == 0)
        #expect(DownloadState.completed.rawValue == 5)
        #expect(UpdateStrategy.alwaysUpdate.rawValue == 0)
        #expect(UpdateStrategy.onlyFetchOnce.rawValue == 1)
        #expect(RemoteMangaStatus.allCases.count == MangaStatus.allCases.count)
        for status in RemoteMangaStatus.allCases {
            _ = status.domainStatus
        }
    }

    @Test("TrackerServiceID includes AniList, MAL, Kitsu, and MangaUpdates with Mihon syncIds")
    func trackerServiceIDMetadataAndMihonSyncIDs() {
        #expect(TrackerServiceID.allCases == [.anilist, .myanimelist, .kitsu, .mangaupdates])
        #expect(TrackerServiceID.anilist.displayName == "AniList")
        #expect(TrackerServiceID.myanimelist.displayName == "MyAnimeList")
        #expect(TrackerServiceID.kitsu.displayName == "Kitsu")
        #expect(TrackerServiceID.mangaupdates.displayName == "MangaUpdates")

        #expect(TrackerServiceID.anilist.usesCredentialLogin == false)
        #expect(TrackerServiceID.myanimelist.usesCredentialLogin == false)
        #expect(TrackerServiceID.kitsu.usesCredentialLogin == true)
        #expect(TrackerServiceID.mangaupdates.usesCredentialLogin == true)

        #expect(TrackerServiceID.myanimelist.mihonSyncID == 1)
        #expect(TrackerServiceID.anilist.mihonSyncID == 2)
        #expect(TrackerServiceID.kitsu.mihonSyncID == 3)
        #expect(TrackerServiceID.mangaupdates.mihonSyncID == 7)

        #expect(TrackerServiceID.from(mihonSyncID: 1) == .myanimelist)
        #expect(TrackerServiceID.from(mihonSyncID: 2) == .anilist)
        #expect(TrackerServiceID.from(mihonSyncID: 3) == .kitsu)
        #expect(TrackerServiceID.from(mihonSyncID: 7) == .mangaupdates)
        #expect(TrackerServiceID.from(mihonSyncID: 99) == nil)
    }
}
