import Foundation
import GRDB
import ShioriCore
import ShioriPersistence
import Testing

@Suite("Extension Persistence (v3_extensions)")
struct ExtensionPersistenceTests {
    @Test func migrationV3IsIdempotentAndCreatesExpectedTables() throws {
        let manager = try DatabaseManager.makeInMemory()
        // Re-running migrator must be a no-op.
        try DatabaseManager.makeMigrator().migrate(manager.writer)

        let tables = try manager.writer.read { db in
            try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type = 'table'")
        }
        #expect(tables.contains("extension_repo"))
        #expect(tables.contains("installed_extension"))
        #expect(tables.contains("extension_log"))
    }

    @Test func repoDeleteSetsInstalledRepoIDToNull() async throws {
        let manager = try DatabaseManager.makeInMemory()
        let repoRepo = GRDBExtensionRepoRepository(databaseManager: manager)
        let extRepo = GRDBInstalledExtensionRepository(databaseManager: manager)

        let savedRepo = try await repoRepo.upsertRepo(
            ExtensionRepo(
                url: "https://example.test/index.min.json",
                name: "Example Repo",
                extensionCount: 1
            )
        )
        let repoID = try #require(savedRepo.id)

        try await extRepo.upsertInstalledExtension(
            InstalledExtension(
                id: "en.example",
                repoID: repoID,
                name: "Example",
                versionName: "1.0.0",
                versionCode: 10000,
                apiVersion: "1.0",
                lang: "en",
                sha256: String(repeating: "a", count: 64),
                bundleRelativePath: "en.example/index.js"
            ),
            syncSource: true
        )

        try await repoRepo.deleteRepo(id: repoID)
        let fetched = try await extRepo.fetchInstalledExtension(id: "en.example")
        #expect(fetched != nil)
        #expect(fetched?.repoID == nil)
    }

    @Test func installedExtensionSyncsSourcePreservesPinnedAndKeepsLibraryOnUninstall() async throws {
        let manager = try DatabaseManager.makeInMemory()
        let extRepo = GRDBInstalledExtensionRepository(databaseManager: manager)
        let sourceRepo = GRDBSourceRepository(databaseManager: manager)
        let mangaRepo = GRDBMangaRepository(databaseManager: manager)
        let chapterRepo = GRDBChapterRepository(databaseManager: manager)

        let installed = InstalledExtension(
            id: "en.demo",
            name: "Demo Source",
            versionName: "1.0.0",
            versionCode: 10000,
            apiVersion: "1.0",
            lang: "en",
            baseURL: "https://demo.test",
            supportsLatest: true,
            sha256: String(repeating: "b", count: 64),
            bundleRelativePath: "en.demo/index.js",
            authors: ["Author A", "Author B"]
        )
        try await extRepo.upsertInstalledExtension(installed, syncSource: true)
        try await sourceRepo.setPinned(sourceID: "en.demo", isPinned: true)

        // Update version; isPinned must stay true.
        var updated = installed
        updated.versionName = "1.1.0"
        updated.versionCode = 10100
        try await extRepo.upsertInstalledExtension(updated, syncSource: true)
        let source = try await sourceRepo.fetchSource(id: "en.demo")
        #expect(source?.isPinned == true)
        #expect(source?.versionName == "1.1.0")

        // Insert favorite manga + chapter linked to source.
        let savedManga = try await mangaRepo.upsertManga(
            Manga(sourceID: "en.demo", url: "/m/1", title: "Saved Manga", isFavorite: true)
        )
        let mangaID = try #require(savedManga.id)
        _ = try await chapterRepo.mergeRemoteChapters(
            mangaID: mangaID,
            chapters: [RemoteChapterDTO(url: "/c/1", name: "Ch 1", chapterNumber: 1.0)]
        )
        // Non-favorite manga must not be counted.
        _ = try await mangaRepo.upsertManga(
            Manga(sourceID: "en.demo", url: "/m/2", title: "Browse Only", isFavorite: false)
        )

        #expect(try await extRepo.countLibraryManga(forSourceID: "en.demo") == 1)

        // Disable syncs both tables.
        try await extRepo.setEnabled(extensionID: "en.demo", isEnabled: false)
        #expect(try await extRepo.fetchInstalledExtension(id: "en.demo")?.isEnabled == false)
        #expect(try await sourceRepo.fetchSource(id: "en.demo")?.isEnabled == false)

        // Uninstall removes installed_extension, disables manga_source, keeps manga & chapter rows.
        try await extRepo.deleteInstalledExtension(id: "en.demo")
        #expect(try await extRepo.fetchInstalledExtension(id: "en.demo") == nil)
        #expect(try await sourceRepo.fetchSource(id: "en.demo")?.isEnabled == false)
        #expect(try await mangaRepo.fetchManga(id: mangaID)?.title == "Saved Manga")
        #expect(try await chapterRepo.fetchChapters(mangaID: mangaID).count == 1)
    }

    @Test func appendLogPrunesBeyondCap() async throws {
        let manager = try DatabaseManager.makeInMemory()
        let extRepo = GRDBInstalledExtensionRepository(databaseManager: manager)

        for i in 1...8 {
            try await extRepo.appendLog(
                PersistedExtensionLog(
                    extensionID: "en.logtest",
                    level: "info",
                    message: "log-\(i)",
                    createdAt: Date(timeIntervalSince1970: Double(i))
                ),
                maxRowsPerExtension: 5
            )
        }

        let logs = try await extRepo.fetchLogs(extensionID: "en.logtest", limit: 20)
        #expect(logs.count == 5)
        #expect(logs.first?.message == "log-8")
        #expect(logs.last?.message == "log-4")

        try await extRepo.clearLogs(extensionID: "en.logtest")
        #expect(try await extRepo.fetchLogs(extensionID: "en.logtest", limit: 20).isEmpty)
    }
}
