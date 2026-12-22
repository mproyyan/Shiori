import Foundation
import Observation
import ShioriCore
import ShioriDownloads

/// ViewModel backing the Downloads Queue screen and download settings sheet.
@MainActor
@Observable
final class DownloadsQueueViewModel {
    private(set) var items: [DownloadQueueItem] = []
    private(set) var status = DownloadCoordinatorStatus()
    var isShowingSettingsSheet = false
    var errorMessage: String?

    var appSettings: AppSettings

    private let downloadRepository: any DownloadRepository
    private let downloadCoordinator: DownloadCoordinator
    private let settingsStore: any AppSettingsStore

    @ObservationIgnored private var queueTask: Task<Void, Never>?
    @ObservationIgnored private var statusTask: Task<Void, Never>?

    var hasFailedItems: Bool {
        items.contains { $0.state == .failed }
    }

    var hasCompletedItems: Bool {
        items.contains { $0.state == .completed }
    }

    var hasActiveOrQueuedItems: Bool {
        items.contains { $0.state == .queued || $0.state == .fetchingPages || $0.state == .downloading }
    }

    init(
        downloadRepository: any DownloadRepository,
        downloadCoordinator: DownloadCoordinator,
        settingsStore: any AppSettingsStore
    ) {
        self.downloadRepository = downloadRepository
        self.downloadCoordinator = downloadCoordinator
        self.settingsStore = settingsStore
        self.appSettings = settingsStore.loadSettings()
    }

    func startObserving() {
        if queueTask == nil {
            queueTask = Task { [weak self] in
                guard let self else { return }
                do {
                    for try await batch in downloadRepository.observeQueue() {
                        if Task.isCancelled { break }
                        self.items = batch
                    }
                } catch is CancellationError {
                    return
                } catch {
                    if !Task.isCancelled {
                        self.errorMessage = error.localizedDescription
                    }
                }
            }
        }
        if statusTask == nil {
            statusTask = Task { [weak self] in
                guard let self else { return }
                let stream = downloadCoordinator.statusUpdates()
                for await snapshot in stream {
                    if Task.isCancelled { break }
                    self.status = snapshot
                }
            }
        }
    }

    func stopObserving() {
        queueTask?.cancel()
        queueTask = nil
        statusTask?.cancel()
        statusTask = nil
    }

    func pauseAll() async {
        await downloadCoordinator.pauseAll(reason: .userPaused)
    }

    func resumeAll() async {
        await downloadCoordinator.resumeAll()
    }

    func pause(_ item: DownloadQueueItem) async {
        await downloadCoordinator.pause(chapterID: item.chapterID)
    }

    func resume(_ item: DownloadQueueItem) async {
        await downloadCoordinator.resume(chapterID: item.chapterID)
    }

    func retry(_ item: DownloadQueueItem) async {
        await downloadCoordinator.retry(chapterID: item.chapterID)
    }

    func retryAllFailed() async {
        await downloadCoordinator.retryAllFailed()
    }

    func cancel(_ item: DownloadQueueItem) async {
        await downloadCoordinator.cancel(chapterID: item.chapterID)
    }

    func clearCompleted() async {
        await downloadCoordinator.clearCompleted()
    }

    func moveToTop(_ item: DownloadQueueItem) async {
        await downloadCoordinator.moveToTop(chapterID: item.chapterID)
    }

    func moveToBottom(_ item: DownloadQueueItem) async {
        await downloadCoordinator.moveToBottom(chapterID: item.chapterID)
    }

    func moveItems(from source: IndexSet, to destination: Int) {
        var reordered = items
        var moving: [DownloadQueueItem] = []
        for idx in source.sorted(by: >) {
            moving.insert(reordered.remove(at: idx), at: 0)
        }
        let adjusted = source.filter { $0 < destination }.count
        let target = max(0, min(reordered.count, destination - adjusted))
        reordered.insert(contentsOf: moving, at: target)
        items = reordered
        let orderedIDs = reordered.map(\.chapterID)
        Task {
            await downloadCoordinator.reorder(orderedChapterIDs: orderedIDs)
        }
    }

    func saveSettings() {
        settingsStore.saveSettings(appSettings)
        Task {
            await downloadCoordinator.settingsDidChange()
        }
    }

    func dismissError() {
        errorMessage = nil
    }
}
