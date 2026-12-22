import Foundation
import ShioriCore
import ShioriDownloads
import ShioriPersistence
import ShioriReader
import Testing

private func makeValidPNG(seed: UInt8 = 0) -> Data {
    // Valid PNG magic header + deterministic payload bytes >= 16 bytes.
    Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, seed, 0xAA, 0xBB, 0xCC])
}

private final class TestSettingsStore: AppSettingsStore, @unchecked Sendable {
    private let lock = NSLock()
    private var settings: AppSettings

    init(_ settings: AppSettings = AppSettings()) {
        self.settings = settings
    }

    func loadSettings() -> AppSettings {
        lock.lock()
        defer { lock.unlock() }
        return settings
    }

    func saveSettings(_ newValue: AppSettings) {
        lock.lock()
        settings = newValue
        lock.unlock()
    }
}

private struct MockCapacityProvider: StorageCapacityProvider, @unchecked Sendable {
    private let lock = NSLock()
    private final class Box: @unchecked Sendable { var bytes: Int64; init(_ b: Int64) { bytes = b } }
    private let box: Box

    init(bytes: Int64) { self.box = Box(bytes) }
    func set(_ bytes: Int64) { lock.lock(); box.bytes = bytes; lock.unlock() }
    func availableCapacityBytes(at url: URL) -> Int64? {
        lock.lock()
        defer { lock.unlock() }
        return box.bytes
    }
}

private final class ScriptedPageSource: PageSource, @unchecked Sendable {
    private let lock = NSLock()
    let pageCount: Int
    var requestedIndices: [Int] = []
    private let handler: @Sendable (Int, Int) async throws -> Data
    private var attemptsByIndex: [Int: Int] = [:]

    init(pageCount: Int, handler: @escaping @Sendable (Int, Int) async throws -> Data) {
        self.pageCount = pageCount
        self.handler = handler
    }

    func loadPages() async throws -> [Page] {
        (0..<pageCount).map { Page(index: $0, imageURL: "https://mock.test/\($0).png") }
    }

    func loadImageData(for page: Page) async throws -> Data {
        let attempt: Int = lock.withLock {
            requestedIndices.append(page.index)
            let next = (attemptsByIndex[page.index] ?? 0) + 1
            attemptsByIndex[page.index] = next
            return next
        }
        return try await handler(page.index, attempt)
    }

    func refreshPageList() async throws -> [Page] {
        try await loadPages()
    }

    func recordedRequests() -> [Int] {
        lock.withLock { requestedIndices }
    }
}

private struct ClosurePageSourceFactory: PageSourceFactory, Sendable {
    let builder: @Sendable (Manga, Chapter) async throws -> any PageSource

    func makePageSource(for manga: Manga, chapter: Chapter) async throws -> any PageSource {
        try await builder(manga, chapter)
    }
}

private final class ConcurrencyRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var activeBySource: [String: Int] = [:]
    private(set) var maxPerSource: [String: Int] = [:]
    private(set) var maxTotalActive = 0

    func enter(sourceID: String) {
        lock.withLock {
            let next = (activeBySource[sourceID] ?? 0) + 1
            activeBySource[sourceID] = next
            maxPerSource[sourceID] = max(maxPerSource[sourceID] ?? 0, next)
            let total = activeBySource.values.reduce(0, +)
            maxTotalActive = max(maxTotalActive, total)
        }
    }

    func leave(sourceID: String) {
        lock.withLock {
            activeBySource[sourceID] = max(0, (activeBySource[sourceID] ?? 0) - 1)
        }
    }

    func snapshot() -> (maxPerSource: [String: Int], maxTotalActive: Int) {
        lock.withLock { (maxPerSource, maxTotalActive) }
    }
}

private struct FailingPageSourceFactory: PageSourceFactory, Sendable {
    func makePageSource(for manga: Manga, chapter: Chapter) async throws -> any PageSource {
        throw DownloadError.networkUnavailable
    }
}

@Suite("ShioriDownloads Engine")
struct DownloadEngineTests {
    private func makeTempDir() -> URL {
        FileManager.default.temporaryDirectory
            .appending(path: "ShioriDLTest-\(UUID().uuidString)", directoryHint: .isDirectory)
    }

    private func waitUntil(timeout: Duration = .seconds(5), _ condition: @escaping @Sendable () async -> Bool) async -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        while clock.now < deadline {
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return await condition()
    }

    private func seed(
        db: DatabaseManager,
        sourceID: String,
        mangaURL: String,
        chapterURLs: [String]
    ) async throws -> (Manga, [Chapter]) {
        _ = try await GRDBSourceRepository(databaseManager: db).upsertSource(
            MangaSource(id: sourceID, name: sourceID, lang: "en")
        )
        let manga = try await GRDBMangaRepository(databaseManager: db).upsertManga(
            Manga(sourceID: sourceID, url: mangaURL, title: "Title \(sourceID)", isFavorite: true)
        )
        let dtos = chapterURLs.enumerated().map {
            RemoteChapterDTO(url: $0.element, name: "Ch \($0.offset + 1)", chapterNumber: Double($0.offset + 1))
        }
        _ = try await GRDBChapterRepository(databaseManager: db).mergeRemoteChapters(
            mangaID: try #require(manga.id),
            chapters: dtos
        )
        let chapters = try await GRDBChapterRepository(databaseManager: db).fetchChapters(mangaID: try #require(manga.id))
        return (manga, chapters)
    }

    @Test("Atomic download, manifest.json, and offline-first reader load in <100ms with zero network")
    func atomicDownloadAndOfflinePlayback() async throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let db = try DatabaseManager.makeInMemory()
        let (manga, chapters) = try await seed(db: db, sourceID: "src.a", mangaURL: "/m/1", chapterURLs: ["/c/1"])
        let chID = try #require(chapters[0].id)

        let fileStore = DownloadFileStore(rootDirectory: dir)
        let downloadRepo = GRDBDownloadRepository(databaseManager: db)
        let settings = TestSettingsStore(AppSettings(storageSafetyReserveBytes: 0))
        let pageSource = ScriptedPageSource(pageCount: 4) { index, _ in
            makeValidPNG(seed: UInt8(index))
        }
        let coordinator = DownloadCoordinator(
            downloadRepository: downloadRepo,
            fileStore: fileStore,
            pageSourceFactory: ClosurePageSourceFactory { _, _ in pageSource },
            settingsStore: settings,
            storageGuard: StorageGuard(capacityProvider: MockCapacityProvider(bytes: 10_000_000_000)),
            networkMonitor: StaticDownloadNetworkMonitor(initialStatus: .wifi),
            retryDelays: [.milliseconds(5)]
        )
        await coordinator.start()
        try await coordinator.enqueue(chapterIDs: [chID])

        let finished = await waitUntil {
            (try? await downloadRepo.fetchItem(chapterID: chID))?.state == .completed
        }
        #expect(finished)

        let mangaID = try #require(manga.id)
        let committed = try #require(
            fileStore.committedDirectoryIfValid(sourceID: manga.sourceID, mangaID: mangaID, chapterID: chID)
        )
        let manifest = try fileStore.readManifest(in: committed)
        #expect(manifest.pages.count == 4)
        #expect(manifest.pages.allSatisfy { $0.sha256.count == 64 && $0.byteSize == 20 })

        // OfflineFirstPageSourceFactory MUST return DownloadedPageSource and never hit FailingPageSourceFactory.
        let offlineFactory = OfflineFirstPageSourceFactory(
            fallbackFactory: FailingPageSourceFactory(),
            fileStore: fileStore
        )
        let start = ContinuousClock().now
        let offlineSource = try await offlineFactory.makePageSource(for: manga, chapter: chapters[0])
        let loadedPages = try await offlineSource.loadPages()
        let firstData = try await offlineSource.loadImageData(for: loadedPages[0])
        let elapsed = ContinuousClock().now - start

        #expect(loadedPages.count == 4)
        #expect(firstData == makeValidPNG(seed: 0))
        #expect(elapsed < .milliseconds(100))
    }

    @Test("Resuming interrupted chapter skips already-verified staged pages")
    func resumeSkipsCompletedStagedPages() async throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let db = try DatabaseManager.makeInMemory()
        let (manga, chapters) = try await seed(db: db, sourceID: "src.resume", mangaURL: "/m/r", chapterURLs: ["/c/1"])
        let mID = try #require(manga.id)
        let chID = try #require(chapters[0].id)

        let fileStore = DownloadFileStore(rootDirectory: dir)
        let stagingDir = try fileStore.prepareStagingDirectory(sourceID: manga.sourceID, mangaID: mID, chapterID: chID)
        for index in 0..<4 {
            _ = try fileStore.writeValidatedPage(index: index, data: makeValidPNG(seed: UInt8(index)), in: stagingDir)
        }
        // Leave an incomplete .part file for page 4 (must be re-downloaded).
        try Data("partial".utf8).write(to: stagingDir.appending(path: "0004.part"))

        let downloadRepo = GRDBDownloadRepository(databaseManager: db)
        _ = try await downloadRepo.enqueue(chapterIDs: [chID])
        // Simulate crash mid-download.
        try await downloadRepo.updateState(
            chapterID: chID,
            state: .downloading,
            downloadedPages: 4,
            totalPages: 8,
            bytesDownloaded: 80,
            retryCount: 0,
            errorCode: nil,
            errorMessage: nil
        )

        let source = ScriptedPageSource(pageCount: 8) { index, _ in
            makeValidPNG(seed: UInt8(index))
        }
        let coordinator = DownloadCoordinator(
            downloadRepository: downloadRepo,
            fileStore: fileStore,
            pageSourceFactory: ClosurePageSourceFactory { _, _ in source },
            settingsStore: TestSettingsStore(AppSettings(
                storageSafetyReserveBytes: 0,
                downloadSettings: DownloadSettings(autoResumeOnLaunch: true)
            )),
            storageGuard: StorageGuard(capacityProvider: MockCapacityProvider(bytes: 10_000_000_000)),
            networkMonitor: StaticDownloadNetworkMonitor(initialStatus: .wifi),
            retryDelays: [.milliseconds(5)]
        )
        await coordinator.start()

        let done = await waitUntil {
            (try? await downloadRepo.fetchItem(chapterID: chID))?.state == .completed
        }
        #expect(done)

        let requested = Set(source.recordedRequests())
        #expect(requested == Set([4, 5, 6, 7]))
    }

    @Test("Rejects fake HTML HTTP 200 payload, retries transient errors, and recovers")
    func rejectsCorruptHTMLAndRetries429() async throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let db = try DatabaseManager.makeInMemory()
        let (_, chapters) = try await seed(db: db, sourceID: "src.flaky", mangaURL: "/m/f", chapterURLs: ["/c/1", "/c/2"])
        let ch1 = try #require(chapters[0].id)
        let ch2 = try #require(chapters[1].id)

        let fileStore = DownloadFileStore(rootDirectory: dir)
        let downloadRepo = GRDBDownloadRepository(databaseManager: db)

        let recoveringSource = ScriptedPageSource(pageCount: 2) { index, attempt in
            if index == 0 && attempt == 1 {
                return Data("<html>Cloudflare challenge</html>".utf8)
            }
            if index == 1 && attempt == 1 {
                throw SourceError.rateLimited(retryAfterSeconds: 0.05)
            }
            return makeValidPNG(seed: UInt8(index))
        }
        let permanentCorruptSource = ScriptedPageSource(pageCount: 1) { _, _ in
            Data("<html>Always broken</html>".utf8)
        }

        let coordinator = DownloadCoordinator(
            downloadRepository: downloadRepo,
            fileStore: fileStore,
            pageSourceFactory: ClosurePageSourceFactory { _, chapter in
                chapter.id == ch1 ? recoveringSource : permanentCorruptSource
            },
            settingsStore: TestSettingsStore(AppSettings(storageSafetyReserveBytes: 0)),
            storageGuard: StorageGuard(capacityProvider: MockCapacityProvider(bytes: 10_000_000_000)),
            networkMonitor: StaticDownloadNetworkMonitor(initialStatus: .wifi),
            retryDelays: [.milliseconds(5), .milliseconds(5)]
        )
        await coordinator.start()
        try await coordinator.enqueue(chapterIDs: [ch1, ch2])

        let finished = await waitUntil {
            let q = (try? await downloadRepo.fetchQueue()) ?? []
            return q.first(where: { $0.chapterID == ch1 })?.state == .completed
                && q.first(where: { $0.chapterID == ch2 })?.state == .failed
        }
        #expect(finished)
        let failed = try #require(try await downloadRepo.fetchItem(chapterID: ch2))
        #expect(failed.lastErrorCode == "invalid_image_data")
    }

    @Test("Caps active downloads to 1 per source while downloading 2 distinct sources concurrently")
    func perSourceConcurrencyCap() async throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let db = try DatabaseManager.makeInMemory()
        let (_, aChapters) = try await seed(db: db, sourceID: "src.one", mangaURL: "/m/a", chapterURLs: ["/a/1", "/a/2"])
        let (_, bChapters) = try await seed(db: db, sourceID: "src.two", mangaURL: "/m/b", chapterURLs: ["/b/1"])
        let ids = [try #require(aChapters[0].id), try #require(aChapters[1].id), try #require(bChapters[0].id)]

        let recorder = ConcurrencyRecorder()
        let factory = ClosurePageSourceFactory { manga, _ in
            ScriptedPageSource(pageCount: 1) { index, _ in
                recorder.enter(sourceID: manga.sourceID)
                try? await Task.sleep(for: .milliseconds(120))
                recorder.leave(sourceID: manga.sourceID)
                return makeValidPNG(seed: UInt8(index))
            }
        }
        let downloadRepo = GRDBDownloadRepository(databaseManager: db)
        let coordinator = DownloadCoordinator(
            downloadRepository: downloadRepo,
            fileStore: DownloadFileStore(rootDirectory: dir),
            pageSourceFactory: factory,
            settingsStore: TestSettingsStore(AppSettings(
                storageSafetyReserveBytes: 0,
                downloadSettings: DownloadSettings(maxConcurrentChapters: 2, maxConcurrentPagesPerChapter: 1)
            )),
            storageGuard: StorageGuard(capacityProvider: MockCapacityProvider(bytes: 10_000_000_000)),
            networkMonitor: StaticDownloadNetworkMonitor(initialStatus: .wifi),
            retryDelays: [.milliseconds(5)]
        )
        await coordinator.start()
        try await coordinator.enqueue(chapterIDs: ids)

        let finished = await waitUntil {
            let q = (try? await downloadRepo.fetchQueue()) ?? []
            return q.count == 3 && q.allSatisfy { $0.state == .completed }
        }
        #expect(finished)
        let snap = recorder.snapshot()
        #expect((snap.maxPerSource["src.one"] ?? 0) <= 1)
        #expect((snap.maxPerSource["src.two"] ?? 0) <= 1)
        #expect(snap.maxTotalActive == 2)
    }

    @Test("Low storage pauses globally and cellular gating pauses/resumes automatically")
    func storageGuardAndWiFiOnlyGating() async throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let db = try DatabaseManager.makeInMemory()
        let (_, chapters) = try await seed(db: db, sourceID: "src.guard", mangaURL: "/m/g", chapterURLs: ["/g/1"])
        let chID = try #require(chapters[0].id)

        let capacity = MockCapacityProvider(bytes: 100 * 1024 * 1024) // 100 MB < 500 MB reserve
        let network = StaticDownloadNetworkMonitor(initialStatus: .cellular)
        let downloadRepo = GRDBDownloadRepository(databaseManager: db)

        let coordinator = DownloadCoordinator(
            downloadRepository: downloadRepo,
            fileStore: DownloadFileStore(rootDirectory: dir),
            pageSourceFactory: ClosurePageSourceFactory { _, _ in
                ScriptedPageSource(pageCount: 1) { _, _ in makeValidPNG() }
            },
            settingsStore: TestSettingsStore(AppSettings(
                downloadsWiFiOnly: true,
                storageSafetyReserveBytes: 500 * 1024 * 1024
            )),
            storageGuard: StorageGuard(capacityProvider: capacity),
            networkMonitor: network,
            retryDelays: [.milliseconds(5)]
        )
        await coordinator.start()
        #expect(await coordinator.currentStatus().pauseReason == .cellularRestricted)

        try await coordinator.enqueue(chapterIDs: [chID])
        try? await Task.sleep(for: .milliseconds(80))
        #expect((try await downloadRepo.fetchItem(chapterID: chID))?.state == .queued)

        // Switching to Wi-Fi triggers scheduler -> StorageGuard catches low space and pauses with .insufficientStorage.
        await network.setStatus(.wifi)
        let pausedForStorage = await waitUntil {
            await coordinator.currentStatus().pauseReason == .insufficientStorage
        }
        #expect(pausedForStorage)

        // Free space -> resumeAll succeeds.
        capacity.set(5_000_000_000)
        await coordinator.resumeAll()
        let completed = await waitUntil {
            (try? await downloadRepo.fetchItem(chapterID: chID))?.state == .completed
        }
        #expect(completed)
    }

    @Test("Blocks deleting chapter open in reader and sweeps orphaned .tmp directories")
    func readerDeletionLockAndOrphanSweep() async throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let db = try DatabaseManager.makeInMemory()
        let (manga, chapters) = try await seed(db: db, sourceID: "src.lock", mangaURL: "/m/l", chapterURLs: ["/l/1", "/l/2"])
        let mID = try #require(manga.id)
        let ch1 = try #require(chapters[0].id)
        let ch2 = try #require(chapters[1].id)

        let fileStore = DownloadFileStore(rootDirectory: dir)
        let downloadRepo = GRDBDownloadRepository(databaseManager: db)

        // Create an orphan .tmp_999 directory and mark ch2 as downloaded in DB without files.
        let orphanDir = try fileStore.prepareStagingDirectory(sourceID: manga.sourceID, mangaID: mID, chapterID: 999)
        _ = try await downloadRepo.enqueue(chapterIDs: [ch1, ch2])
        try await downloadRepo.markChapterCompleted(chapterID: ch2, totalPages: 1, bytesDownloaded: 20)

        let coordinator = DownloadCoordinator(
            downloadRepository: downloadRepo,
            fileStore: fileStore,
            pageSourceFactory: ClosurePageSourceFactory { _, _ in
                ScriptedPageSource(pageCount: 1) { _, _ in makeValidPNG() }
            },
            settingsStore: TestSettingsStore(AppSettings(storageSafetyReserveBytes: 0)),
            storageGuard: StorageGuard(capacityProvider: MockCapacityProvider(bytes: 10_000_000_000)),
            networkMonitor: StaticDownloadNetworkMonitor(initialStatus: .wifi),
            retryDelays: [.milliseconds(5)]
        )
        await coordinator.start()

        // Orphan removed & missing committed ch2 reconciled in DB.
        #expect(!FileManager.default.fileExists(atPath: orphanDir.path(percentEncoded: false)))
        let afterSweep = try await GRDBChapterRepository(databaseManager: db).fetchChapters(mangaID: mID)
        #expect(afterSweep.first(where: { $0.id == ch2 })?.isDownloaded == false)

        // Wait for ch1 to finish downloading, then lock it in reader.
        let ch1Done = await waitUntil {
            (try? await downloadRepo.fetchItem(chapterID: ch1))?.state == .completed
        }
        #expect(ch1Done)

        await coordinator.markReaderChapterActive(ch1)
        await #expect(throws: DownloadError.chapterInUseByReader(ch1)) {
            try await coordinator.deleteDownloadedChapter(sourceID: manga.sourceID, mangaID: mID, chapterID: ch1)
        }

        await coordinator.markReaderChapterInactive(ch1)
        try await coordinator.deleteDownloadedChapter(sourceID: manga.sourceID, mangaID: mID, chapterID: ch1)
        let afterDelete = try await GRDBChapterRepository(databaseManager: db).fetchChapters(mangaID: mID)
        #expect(afterDelete.first(where: { $0.id == ch1 })?.isDownloaded == false)
    }
}
