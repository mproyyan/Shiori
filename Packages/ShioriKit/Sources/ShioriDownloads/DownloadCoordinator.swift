import Foundation
import ShioriCore
import ShioriReader

/// Live scheduling state published by `DownloadCoordinator` for queue banners and badges.
public struct DownloadCoordinatorStatus: Sendable, Equatable {
    public let isGloballyPaused: Bool
    public let pauseReason: DownloadPauseReason?
    public let activeChapterCount: Int

    public init(
        isGloballyPaused: Bool = false,
        pauseReason: DownloadPauseReason? = nil,
        activeChapterCount: Int = 0
    ) {
        self.isGloballyPaused = isGloballyPaused
        self.pauseReason = pauseReason
        self.activeChapterCount = activeChapterCount
    }
}

/// Actor-isolated download scheduler managing concurrency, retries, resume, storage guards, and deletion locks.
public actor DownloadCoordinator {
    public let downloadRepository: any DownloadRepository
    public let fileStore: DownloadFileStore
    private let pageSourceFactory: any PageSourceFactory
    private let settingsStore: any AppSettingsStore
    private let storageGuard: StorageGuard
    private let networkMonitor: any DownloadNetworkMonitoring
    private let retryDelays: [Duration]

    private var isStarted = false
    private var isGloballyPaused = false
    private var pauseReason: DownloadPauseReason?
    private var activeChapterTasks: [Int64: Task<Void, Never>] = [:]
    private var activeSourceByChapter: [Int64: String] = [:]
    private var activeSourceIDs: Set<String> = []
    private var cancelledChapterIDs: Set<Int64> = []
    private var pausedChapterIDs: Set<Int64> = []
    private var activeReaderChapterIDs: Set<Int64> = []
    private var networkObservationTask: Task<Void, Never>?
    private var statusContinuations: [UUID: AsyncStream<DownloadCoordinatorStatus>.Continuation] = [:]

    public init(
        downloadRepository: any DownloadRepository,
        fileStore: DownloadFileStore,
        pageSourceFactory: any PageSourceFactory,
        settingsStore: any AppSettingsStore,
        storageGuard: StorageGuard = StorageGuard(),
        networkMonitor: any DownloadNetworkMonitoring = SystemDownloadNetworkMonitor(),
        retryDelays: [Duration] = [.seconds(1), .seconds(3), .seconds(9)]
    ) {
        self.downloadRepository = downloadRepository
        self.fileStore = fileStore
        self.pageSourceFactory = pageSourceFactory
        self.settingsStore = settingsStore
        self.storageGuard = storageGuard
        self.networkMonitor = networkMonitor
        self.retryDelays = retryDelays
    }

    public func currentStatus() -> DownloadCoordinatorStatus {
        DownloadCoordinatorStatus(
            isGloballyPaused: isGloballyPaused,
            pauseReason: pauseReason,
            activeChapterCount: activeChapterTasks.count
        )
    }

    nonisolated public func statusUpdates() -> AsyncStream<DownloadCoordinatorStatus> {
        AsyncStream { continuation in
            let id = UUID()
            Task {
                await self.registerStatusObserver(id: id, continuation: continuation)
            }
            continuation.onTermination = { _ in
                Task {
                    await self.unregisterStatusObserver(id: id)
                }
            }
        }
    }

    /// Performs startup recovery, sweeps orphaned temp directories, starts network gating, and kicks scheduling.
    public func start() async {
        guard !isStarted else { return }
        isStarted = true

        let settings = settingsStore.loadSettings()
        let recoverTarget: DownloadState = settings.downloadSettings.autoResumeOnLaunch ? .queued : .paused
        _ = try? await downloadRepository.transitionStates(
            from: [.fetchingPages, .downloading],
            to: recoverTarget
        )

        let queue = (try? await downloadRepository.fetchQueue()) ?? []
        let activeStagingIDs = Set(
            queue
                .filter { $0.state != .completed && $0.state != .failed }
                .map(\.chapterID)
        )
        let downloaded = ((try? await downloadRepository.fetchDownloadedChapters(mangaID: nil)) ?? [])
            .compactMap { pair -> (sourceID: String, mangaID: Int64, chapterID: Int64)? in
                guard let chapterID = pair.chapter.id else { return nil }
                return (sourceID: pair.manga.sourceID, mangaID: pair.chapter.mangaID, chapterID: chapterID)
            }
        let missingChapterIDs = fileStore.sweepOrphans(
            activeStagingChapterIDs: activeStagingIDs,
            downloadedChapters: downloaded
        )
        if !missingChapterIDs.isEmpty {
            try? await downloadRepository.markChaptersDeleted(chapterIDs: missingChapterIDs)
        }

        let initialNetwork = await networkMonitor.currentStatus()
        applyNetworkStatus(initialNetwork)

        networkObservationTask = Task { [weak self] in
            guard let self else { return }
            let stream = self.networkMonitor.statusUpdates()
            for await status in stream {
                if Task.isCancelled { break }
                await self.applyNetworkStatus(status)
            }
        }

        await scheduleIfNeeded()
    }

    public func stop() async {
        networkObservationTask?.cancel()
        networkObservationTask = nil
        await networkMonitor.stop()
        for task in activeChapterTasks.values {
            task.cancel()
        }
        isStarted = false
    }

    public func enqueue(chapterIDs: [Int64]) async throws {
        _ = try await downloadRepository.enqueue(chapterIDs: chapterIDs)
        if pauseReason == .userPaused {
            // Keep explicit user pause unless they resume manually.
            publishStatus()
            return
        }
        await scheduleIfNeeded()
    }

    public func pauseAll(reason: DownloadPauseReason = .userPaused) async {
        isGloballyPaused = true
        pauseReason = reason
        publishStatus()

        for (chapterID, task) in activeChapterTasks {
            pausedChapterIDs.insert(chapterID)
            task.cancel()
        }
        _ = try? await downloadRepository.transitionStates(
            from: [.fetchingPages, .downloading],
            to: .paused
        )
    }

    public func resumeAll() async {
        let network = await networkMonitor.currentStatus()
        if let restriction = evaluateNetworkRestriction(network) {
            isGloballyPaused = true
            pauseReason = restriction
            publishStatus()
            return
        }

        let reserve = settingsStore.loadSettings().storageSafetyReserveBytes
        do {
            try storageGuard.checkCapacity(at: fileStore.rootDirectory, minimumReserveBytes: reserve)
        } catch {
            isGloballyPaused = true
            pauseReason = .insufficientStorage
            publishStatus()
            return
        }

        isGloballyPaused = false
        pauseReason = nil
        pausedChapterIDs.removeAll()
        _ = try? await downloadRepository.transitionStates(from: [.paused], to: .queued)
        publishStatus()
        await scheduleIfNeeded()
    }

    public func pause(chapterID: Int64) async {
        pausedChapterIDs.insert(chapterID)
        if let task = activeChapterTasks[chapterID] {
            task.cancel()
        } else {
            try? await downloadRepository.updateState(
                chapterID: chapterID,
                state: .paused,
                downloadedPages: nil,
                totalPages: nil,
                bytesDownloaded: nil,
                retryCount: nil,
                errorCode: nil,
                errorMessage: nil
            )
        }
    }

    public func resume(chapterID: Int64) async {
        pausedChapterIDs.remove(chapterID)
        try? await downloadRepository.updateState(
            chapterID: chapterID,
            state: .queued,
            downloadedPages: nil,
            totalPages: nil,
            bytesDownloaded: nil,
            retryCount: 0,
            errorCode: nil,
            errorMessage: nil
        )
        if isGloballyPaused && pauseReason == .userPaused {
            isGloballyPaused = false
            pauseReason = nil
            publishStatus()
        }
        await scheduleIfNeeded()
    }

    public func cancel(chapterID: Int64) async {
        cancelledChapterIDs.insert(chapterID)
        if let task = activeChapterTasks[chapterID] {
            task.cancel()
            return
        }
        if let item = try? await downloadRepository.fetchItem(chapterID: chapterID) {
            fileStore.removeStaging(sourceID: item.sourceID, mangaID: item.mangaID, chapterID: chapterID)
        }
        try? await downloadRepository.removeFromQueue(chapterIDs: [chapterID])
        cancelledChapterIDs.remove(chapterID)
    }

    public func retry(chapterID: Int64) async {
        try? await downloadRepository.updateState(
            chapterID: chapterID,
            state: .queued,
            downloadedPages: nil,
            totalPages: nil,
            bytesDownloaded: nil,
            retryCount: 0,
            errorCode: nil,
            errorMessage: nil
        )
        if isGloballyPaused && pauseReason == .userPaused {
            isGloballyPaused = false
            pauseReason = nil
            publishStatus()
        }
        await scheduleIfNeeded()
    }

    public func retryAllFailed() async {
        _ = try? await downloadRepository.transitionStates(from: [.failed], to: .queued)
        await scheduleIfNeeded()
    }

    public func clearCompleted() async {
        try? await downloadRepository.clearCompleted()
    }

    public func reorder(orderedChapterIDs: [Int64]) async {
        try? await downloadRepository.reorderQueue(orderedChapterIDs: orderedChapterIDs)
        await scheduleIfNeeded()
    }

    public func moveToTop(chapterID: Int64) async {
        try? await downloadRepository.moveToTop(chapterID: chapterID)
        await scheduleIfNeeded()
    }

    public func moveToBottom(chapterID: Int64) async {
        try? await downloadRepository.moveToBottom(chapterID: chapterID)
        await scheduleIfNeeded()
    }

    public func settingsDidChange() async {
        let network = await networkMonitor.currentStatus()
        applyNetworkStatus(network)
        await scheduleIfNeeded()
    }

    // MARK: - Reader Lock & Deletion Management

    public func markReaderChapterActive(_ chapterID: Int64) {
        activeReaderChapterIDs.insert(chapterID)
    }

    public func markReaderChapterInactive(_ chapterID: Int64) {
        activeReaderChapterIDs.remove(chapterID)
    }

    public func isReaderChapterActive(_ chapterID: Int64) -> Bool {
        activeReaderChapterIDs.contains(chapterID)
    }

    public func deleteDownloadedChapter(sourceID: String, mangaID: Int64, chapterID: Int64) async throws {
        guard !activeReaderChapterIDs.contains(chapterID) else {
            throw DownloadError.chapterInUseByReader(chapterID)
        }
        fileStore.removeCommitted(sourceID: sourceID, mangaID: mangaID, chapterID: chapterID)
        fileStore.removeStaging(sourceID: sourceID, mangaID: mangaID, chapterID: chapterID)
        try await downloadRepository.markChaptersDeleted(chapterIDs: [chapterID])
    }

    public func deleteDownloadedManga(sourceID: String, mangaID: Int64) async throws {
        let chapters = try await downloadRepository.fetchDownloadedChapters(mangaID: mangaID)
        let chapterIDs = chapters.compactMap(\.chapter.id)
        if let activeID = chapterIDs.first(where: { activeReaderChapterIDs.contains($0) }) {
            throw DownloadError.chapterInUseByReader(activeID)
        }
        fileStore.removeMangaDirectory(sourceID: sourceID, mangaID: mangaID)
        try await downloadRepository.markChaptersDeleted(chapterIDs: chapterIDs)
    }

    @discardableResult
    public func deleteAllReadDownloads() async throws -> Int {
        let readChapters = try await downloadRepository.fetchReadDownloadedChapters()
        var deletedIDs: [Int64] = []
        for pair in readChapters {
            guard let chapterID = pair.chapter.id, !activeReaderChapterIDs.contains(chapterID) else {
                continue
            }
            fileStore.removeCommitted(sourceID: pair.manga.sourceID, mangaID: pair.chapter.mangaID, chapterID: chapterID)
            deletedIDs.append(chapterID)
        }
        if !deletedIDs.isEmpty {
            try await downloadRepository.markChaptersDeleted(chapterIDs: deletedIDs)
        }
        return deletedIDs.count
    }

    public func deleteAllDownloads() async throws {
        if let activeID = activeReaderChapterIDs.first {
            throw DownloadError.chapterInUseByReader(activeID)
        }
        let downloaded = try await downloadRepository.fetchDownloadedChapters(mangaID: nil)
        let ids = downloaded.compactMap(\.chapter.id)
        fileStore.removeAllDownloads()
        if !ids.isEmpty {
            try await downloadRepository.markChaptersDeleted(chapterIDs: ids)
        }
    }

    public func handleChapterMarkedRead(sourceID: String, mangaID: Int64, chapterID: Int64) async {
        let policy = settingsStore.loadSettings().downloadSettings.autoDeleteAfterRead
        guard policy == .automatic, !activeReaderChapterIDs.contains(chapterID) else {
            return
        }
        try? await deleteDownloadedChapter(sourceID: sourceID, mangaID: mangaID, chapterID: chapterID)
    }

    // MARK: - Scheduling

    private func evaluateNetworkRestriction(_ network: DownloadNetworkStatus) -> DownloadPauseReason? {
        if !network.isConnected {
            return .offline
        }
        if settingsStore.loadSettings().downloadsWiFiOnly && network.isExpensive {
            return .cellularRestricted
        }
        return nil
    }

    private func applyNetworkStatus(_ status: DownloadNetworkStatus) {
        if let restriction = evaluateNetworkRestriction(status) {
            if pauseReason != .userPaused && pauseReason != .insufficientStorage {
                let wasDifferent = pauseReason != restriction || !isGloballyPaused
                isGloballyPaused = true
                pauseReason = restriction
                if wasDifferent {
                    publishStatus()
                    for (chapterID, task) in activeChapterTasks {
                        pausedChapterIDs.insert(chapterID)
                        task.cancel()
                    }
                }
            }
        } else if pauseReason == .offline || pauseReason == .cellularRestricted {
            isGloballyPaused = false
            pauseReason = nil
            pausedChapterIDs.removeAll()
            publishStatus()
            Task {
                _ = try? await self.downloadRepository.transitionStates(from: [.paused], to: .queued)
                await self.scheduleIfNeeded()
            }
        }
    }

    private func scheduleIfNeeded() async {
        guard !isGloballyPaused else {
            publishStatus()
            return
        }

        let maxChapters = settingsStore.loadSettings().downloadSettings.maxConcurrentChapters
        guard activeChapterTasks.count < maxChapters else {
            publishStatus()
            return
        }

        let queue = (try? await downloadRepository.fetchQueue()) ?? []
        let candidates = queue.filter { $0.state == .queued }

        for item in candidates {
            guard activeChapterTasks.count < maxChapters else { break }
            guard activeChapterTasks[item.chapterID] == nil else { continue }
            // Per-source cap: maximum 1 active chapter per source to respect rate limits.
            guard !activeSourceIDs.contains(item.sourceID) else { continue }

            activeSourceIDs.insert(item.sourceID)
            activeSourceByChapter[item.chapterID] = item.sourceID

            let task = Task { [weak self] in
                guard let self else { return }
                await self.runChapterDownload(item: item)
            }
            activeChapterTasks[item.chapterID] = task
        }

        publishStatus()
    }

    private func runChapterDownload(item: DownloadQueueItem) async {
        defer {
            activeChapterTasks.removeValue(forKey: item.chapterID)
            if let sourceID = activeSourceByChapter.removeValue(forKey: item.chapterID) {
                activeSourceIDs.remove(sourceID)
            }
            publishStatus()
            Task {
                await self.scheduleIfNeeded()
            }
        }

        let settings = settingsStore.loadSettings()
        let reserve = settings.storageSafetyReserveBytes
        let maxPagesConcurrency = settings.downloadSettings.maxConcurrentPagesPerChapter

        do {
            try Task.checkCancellation()
            try storageGuard.checkCapacity(at: fileStore.rootDirectory, minimumReserveBytes: reserve)

            try await downloadRepository.updateState(
                chapterID: item.chapterID,
                state: .fetchingPages,
                downloadedPages: nil,
                totalPages: nil,
                bytesDownloaded: nil,
                retryCount: nil,
                errorCode: nil,
                errorMessage: nil
            )

            guard let context = try await downloadRepository.fetchChapterContext(chapterID: item.chapterID) else {
                throw DownloadError.chapterNotFound(item.chapterID)
            }

            let source = try await pageSourceFactory.makePageSource(for: context.manga, chapter: context.chapter)
            let pages = try await source.loadPages()
            guard !pages.isEmpty else {
                throw DownloadError.emptyPageList
            }

            let stagingDir = try fileStore.prepareStagingDirectory(
                sourceID: context.manga.sourceID,
                mangaID: context.chapter.mangaID,
                chapterID: item.chapterID
            )

            var completedEntries: [DownloadedPageManifestEntry] = []
            var pendingPages: [Page] = []
            for page in pages {
                if let existing = fileStore.existingValidPage(index: page.index, in: stagingDir) {
                    completedEntries.append(existing)
                } else {
                    pendingPages.append(page)
                }
            }

            var bytesDownloaded: Int64 = completedEntries.reduce(0) { $0 + $1.byteSize }
            try await downloadRepository.updateState(
                chapterID: item.chapterID,
                state: .downloading,
                downloadedPages: completedEntries.count,
                totalPages: pages.count,
                bytesDownloaded: bytesDownloaded,
                retryCount: nil,
                errorCode: nil,
                errorMessage: nil
            )

            let store = fileStore
            let guardChecker = storageGuard
            let delays = retryDelays
            let downloadRepo = downloadRepository

            if !pendingPages.isEmpty {
                try await withThrowingTaskGroup(of: DownloadedPageManifestEntry.self) { group in
                    var iterator = pendingPages.makeIterator()
                    var inFlight = 0

                    func enqueueNext() {
                        guard let nextPage = iterator.next() else { return }
                        inFlight += 1
                        group.addTask {
                            try Task.checkCancellation()
                            if nextPage.index % 5 == 0 {
                                try guardChecker.checkCapacity(
                                    at: store.rootDirectory,
                                    minimumReserveBytes: reserve
                                )
                            }
                            return try await Self.downloadPageWithRetry(
                                page: nextPage,
                                source: source,
                                stagingDir: stagingDir,
                                fileStore: store,
                                retryDelays: delays
                            )
                        }
                    }

                    for _ in 0..<min(maxPagesConcurrency, pendingPages.count) {
                        enqueueNext()
                    }

                    while let entry = try await group.next() {
                        inFlight -= 1
                        completedEntries.append(entry)
                        bytesDownloaded += entry.byteSize
                        try await downloadRepo.updateState(
                            chapterID: item.chapterID,
                            state: .downloading,
                            downloadedPages: completedEntries.count,
                            totalPages: pages.count,
                            bytesDownloaded: bytesDownloaded,
                            retryCount: nil,
                            errorCode: nil,
                            errorMessage: nil
                        )
                        try Task.checkCancellation()
                        if inFlight < maxPagesConcurrency {
                            enqueueNext()
                        }
                    }
                }
            }

            try Task.checkCancellation()
            let totalBytes = try fileStore.promoteStagingToCommitted(
                sourceID: context.manga.sourceID,
                mangaID: context.chapter.mangaID,
                chapterID: item.chapterID,
                pages: completedEntries
            )
            try await downloadRepository.markChapterCompleted(
                chapterID: item.chapterID,
                totalPages: pages.count,
                bytesDownloaded: totalBytes
            )
            pausedChapterIDs.remove(item.chapterID)
            cancelledChapterIDs.remove(item.chapterID)
        } catch is CancellationError {
            if cancelledChapterIDs.remove(item.chapterID) != nil {
                fileStore.removeStaging(sourceID: item.sourceID, mangaID: item.mangaID, chapterID: item.chapterID)
                try? await downloadRepository.removeFromQueue(chapterIDs: [item.chapterID])
            } else {
                pausedChapterIDs.remove(item.chapterID)
                try? await downloadRepository.updateState(
                    chapterID: item.chapterID,
                    state: .paused,
                    downloadedPages: nil,
                    totalPages: nil,
                    bytesDownloaded: nil,
                    retryCount: nil,
                    errorCode: nil,
                    errorMessage: nil
                )
            }
        } catch let error as DownloadError {
            if case .insufficientStorage = error {
                isGloballyPaused = true
                pauseReason = .insufficientStorage
                publishStatus()
                try? await downloadRepository.updateState(
                    chapterID: item.chapterID,
                    state: .paused,
                    downloadedPages: nil,
                    totalPages: nil,
                    bytesDownloaded: nil,
                    retryCount: nil,
                    errorCode: error.errorCode,
                    errorMessage: error.localizedDescription
                )
                for (otherID, task) in activeChapterTasks where otherID != item.chapterID {
                    pausedChapterIDs.insert(otherID)
                    task.cancel()
                }
            } else {
                try? await downloadRepository.updateState(
                    chapterID: item.chapterID,
                    state: .failed,
                    downloadedPages: nil,
                    totalPages: nil,
                    bytesDownloaded: nil,
                    retryCount: item.retryCount + 1,
                    errorCode: error.errorCode,
                    errorMessage: error.localizedDescription
                )
            }
        } catch {
            try? await downloadRepository.updateState(
                chapterID: item.chapterID,
                state: .failed,
                downloadedPages: nil,
                totalPages: nil,
                bytesDownloaded: nil,
                retryCount: item.retryCount + 1,
                errorCode: "download_error",
                errorMessage: error.localizedDescription
            )
        }
    }

    private static func downloadPageWithRetry(
        page: Page,
        source: any PageSource,
        stagingDir: URL,
        fileStore: DownloadFileStore,
        retryDelays: [Duration]
    ) async throws -> DownloadedPageManifestEntry {
        let maxAttempts = retryDelays.count + 1
        var lastError: Error?

        for attempt in 0..<maxAttempts {
            try Task.checkCancellation()
            do {
                let data = try await source.loadImageData(for: page)
                return try fileStore.writeValidatedPage(index: page.index, data: data, in: stagingDir)
            } catch is CancellationError {
                throw CancellationError()
            } catch let dlError as DownloadError {
                if case .insufficientStorage = dlError { throw dlError }
                lastError = dlError
            } catch let srcError as SourceError {
                lastError = srcError
                if case .rateLimited(let retryAfter) = srcError, attempt + 1 < maxAttempts {
                    let clampedSeconds = min(60.0, max(0.05, retryAfter ?? 1.0))
                    try await Task.sleep(for: .milliseconds(Int64(clampedSeconds * 1000)))
                    continue
                }
            } catch {
                lastError = error
            }

            if attempt + 1 < maxAttempts {
                try await Task.sleep(for: retryDelays[attempt])
            }
        }

        if let dlError = lastError as? DownloadError {
            throw dlError
        }
        if let srcError = lastError as? SourceError {
            switch srcError {
            case .httpStatus(let code, let message):
                let detail = message ?? HTTPURLResponse.localizedString(forStatusCode: code)
                throw DownloadError.sourceFailure(code: "http_\(code)", message: "HTTP \(code): \(detail)")
            case .rateLimited:
                throw DownloadError.sourceFailure(code: "http_429", message: "Rate limited by source.")
            case .invalidImageData:
                throw DownloadError.invalidImageData(page.index)
            default:
                throw DownloadError.sourceFailure(code: "source_error", message: srcError.localizedDescription)
            }
        }
        throw DownloadError.sourceFailure(
            code: "network_error",
            message: lastError?.localizedDescription ?? "Failed to download page \(page.index + 1)."
        )
    }

    private func registerStatusObserver(
        id: UUID,
        continuation: AsyncStream<DownloadCoordinatorStatus>.Continuation
    ) {
        statusContinuations[id] = continuation
        continuation.yield(currentStatus())
    }

    private func unregisterStatusObserver(id: UUID) {
        statusContinuations.removeValue(forKey: id)
    }

    private func publishStatus() {
        let snapshot = currentStatus()
        for continuation in statusContinuations.values {
            continuation.yield(snapshot)
        }
    }
}
