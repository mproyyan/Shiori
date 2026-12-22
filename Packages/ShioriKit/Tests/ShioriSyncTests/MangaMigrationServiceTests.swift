import Foundation
import GRDB
import ShioriCore
import ShioriPersistence
@testable import ShioriSync
import Testing

private struct MockMigrationSourceClient: SourceClient {
    let sourceID: String
    let details: RemoteMangaDTO
    let chapters: [RemoteChapterDTO]

    func getPopularManga(page: Int) async throws -> MangaPageDTO { .init(entries: [], hasNextPage: false) }
    func getLatestUpdates(page: Int) async throws -> MangaPageDTO { .init(entries: [], hasNextPage: false) }
    func searchManga(query: String, page: Int, filters: [FilterValue]) async throws -> MangaPageDTO {
        .init(entries: [details], hasNextPage: false)
    }
    func getFilterList() async throws -> [FilterDefinition] { [] }
    func getMangaDetails(mangaURL: String) async throws -> RemoteMangaDTO { details }
    func getChapterList(mangaURL: String) async throws -> [RemoteChapterDTO] { chapters }
    func getPageList(chapterURL: String) async throws -> [RemotePageDTO] { [] }
    func getImageRequest(page: RemotePageDTO) async throws -> ImageRequestDTO {
        .init(url: page.imageURL ?? "", headers: [:])
    }
}

@Suite("MangaMigrationService")
struct MangaMigrationServiceTests {
    @Test("Migrates an imported Mihon .tachibk manga to an online Shiori extension end-to-end")
    func migrateFromTachibkToOnlineExtension() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "ShioriMigTest-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: dir) }

        let db = try DatabaseManager.makeInMemory()
        let mangaRepo = GRDBMangaRepository(databaseManager: db)
        let chapterRepo = GRDBChapterRepository(databaseManager: db)
        let trackerRepo = GRDBTrackerRepository(databaseManager: db)
        let sourceRepo = GRDBSourceRepository(databaseManager: db)
        let migrationRepo = GRDBMigrationRepository(databaseManager: db)

        // Build synthetic Mihon .tachibk backup with unmapped source 987654321.
        var writer = ProtobufWireWriter()
        writer.writeMessageField(tag: 101) { s in
            s.writeStringField(tag: 1, value: "Old Mihon Source")
            s.writeInt64Field(tag: 2, value: 987654321)
        }
        writer.writeMessageField(tag: 2) { c in
            c.writeStringField(tag: 1, value: "Reading")
            c.writeInt64Field(tag: 2, value: 0, omitIfZero: false)
        }
        writer.writeMessageField(tag: 1) { m in
            m.writeInt64Field(tag: 1, value: 987654321)
            m.writeStringField(tag: 2, value: "/title/frieren")
            m.writeStringField(tag: 3, value: "Frieren")
            m.writeBoolField(tag: 100, value: true)
            m.writeInt64Field(tag: 17, value: 0, omitIfZero: false)
            m.writeMessageField(tag: 16) { ch in
                ch.writeStringField(tag: 1, value: "/ch/1")
                ch.writeStringField(tag: 2, value: "Chapter 1")
                ch.writeBoolField(tag: 4, value: true)
                ch.writeFloatField(tag: 9, value: 1.0)
            }
            m.writeMessageField(tag: 18) { t in
                t.writeInt32Field(tag: 1, value: 3) // Kitsu
                t.writeInt64Field(tag: 3, value: 56355)
                t.writeStringField(tag: 5, value: "Sousou no Frieren")
                t.writeFloatField(tag: 6, value: 1.0)
                t.writeInt32Field(tag: 9, value: 1)
            }
        }
        let tachibk = try GzipCodec.compress(writer.data)

        final class NoopSettings: AppSettingsStore, @unchecked Sendable {
            func loadSettings() -> AppSettings { AppSettings() }
            func saveSettings(_ settings: AppSettings) {}
        }
        let backupService = BackupService(databaseManager: db, settingsStore: NoopSettings(), backupsDirectory: dir)
        _ = try await backupService.restoreBackup(data: tachibk, mode: .merge)

        let mihonManga = try #require(
            try await migrationRepo.fetchFavoritedManga(forSourceID: "mihon.987654321").first
        )
        let fullSourceManga = try #require(try await mangaRepo.fetchManga(id: mihonManga.id))

        try await sourceRepo.upsertSource(MangaSource(id: "en.demo", name: "Demo Ext", lang: "en", isEnabled: true))
        let targetDTO = RemoteMangaDTO(
            url: "/demo/frieren",
            title: "Sousou no Frieren",
            author: "Kanehito Yamada",
            status: .ongoing,
            thumbnailURL: "https://example.org/cover.jpg"
        )
        let mockClient = MockMigrationSourceClient(
            sourceID: "en.demo",
            details: targetDTO,
            chapters: [
                RemoteChapterDTO(url: "/demo/frieren/1", name: "Ch. 1", chapterNumber: 1.0),
                RemoteChapterDTO(url: "/demo/frieren/2", name: "Ch. 2", chapterNumber: 2.0)
            ]
        )

        final class DeleteRecorder: @unchecked Sendable {
            private let lock = NSLock()
            var deleted: [(String, Int64)] = []
            func record(_ s: String, _ id: Int64) { lock.lock(); deleted.append((s, id)); lock.unlock() }
            func snapshot() -> [(String, Int64)] { lock.lock(); defer { lock.unlock() }; return deleted }
        }
        let deleteRecorder = DeleteRecorder()

        let service = MangaMigrationService(
            migrationRepository: migrationRepo,
            mangaRepository: mangaRepo,
            chapterRepository: chapterRepo,
            clientProvider: { _ in mockClient },
            deleteDownloadsAction: { srcID, mangaID in
                deleteRecorder.record(srcID, mangaID)
            }
        )

        let result = try await service.migrate(
            sourceManga: fullSourceManga,
            targetSourceID: "en.demo",
            targetDTO: targetDTO,
            options: MigrationOptions(mode: .migrate, deleteOldDownloads: true)
        )

        #expect(result.targetSourceID == "en.demo")
        #expect(result.matchedChaptersCount == 1)
        #expect(result.transferredCategoriesCount == 1)
        #expect(result.transferredTrackersCount == 1)
        #expect(result.deletedOldDownloads == true)

        let deletedCalls = deleteRecorder.snapshot()
        #expect(deletedCalls.count == 1)
        #expect(deletedCalls[0].0 == "mihon.987654321")

        let targetChapters = try await chapterRepo.fetchChapters(mangaID: result.targetMangaID)
        #expect(targetChapters.first { $0.chapterNumber == 1.0 }?.isRead == true)
        #expect(targetChapters.first { $0.chapterNumber == 2.0 }?.isRead == false)
        let targetCatCount = try await db.writer.read { dbConn in
            try Int.fetchOne(dbConn, sql: "SELECT COUNT(*) FROM manga_category WHERE manga_id = ?", arguments: [result.targetMangaID])
        }
        #expect(targetCatCount == 1)
        #expect(try await trackerRepo.fetchBindings(mangaID: result.targetMangaID).first?.serviceID == .kitsu)
        #expect(try await migrationRepo.fetchFavoritedManga(forSourceID: "mihon.987654321").isEmpty)
    }
}
