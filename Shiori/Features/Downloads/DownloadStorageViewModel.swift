import Foundation
import Observation
import ShioriCore
import ShioriDownloads

/// ViewModel backing the Download Storage screen with per-manga breakdown and safe deletions.
@MainActor
@Observable
final class DownloadStorageViewModel {
    private(set) var summaries: [MangaStorageSummary] = []
    private(set) var totalUsedBytes: Int64 = 0
    private(set) var freeDeviceBytes: Int64?
    private(set) var safetyReserveBytes: Int64 = 0
    private(set) var isWorking = false
    var statusMessage: String?
    var errorMessage: String?

    private let downloadRepository: any DownloadRepository
    private let downloadCoordinator: DownloadCoordinator
    private let fileStore: DownloadFileStore
    private let storageGuard: StorageGuard
    private let settingsStore: any AppSettingsStore

    var totalReadChapterCount: Int {
        summaries.reduce(0) { $0 + $1.readDownloadedChapterCount }
    }

    init(
        downloadRepository: any DownloadRepository,
        downloadCoordinator: DownloadCoordinator,
        fileStore: DownloadFileStore,
        storageGuard: StorageGuard,
        settingsStore: any AppSettingsStore
    ) {
        self.downloadRepository = downloadRepository
        self.downloadCoordinator = downloadCoordinator
        self.fileStore = fileStore
        self.storageGuard = storageGuard
        self.settingsStore = settingsStore
    }

    func refresh() async {
        do {
            summaries = try await downloadRepository.fetchStorageBreakdown()
            totalUsedBytes = summaries.reduce(0) { $0 + $1.totalBytes }
            freeDeviceBytes = storageGuard.availableBytes(at: fileStore.rootDirectory)
            safetyReserveBytes = settingsStore.loadSettings().storageSafetyReserveBytes
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func deleteMangaDownloads(_ summary: MangaStorageSummary) async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await downloadCoordinator.deleteDownloadedManga(sourceID: summary.sourceID, mangaID: summary.id)
            statusMessage = "Deleted downloads for \(summary.title)."
            await refresh()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func deleteAllRead() async {
        isWorking = true
        defer { isWorking = false }
        do {
            let count = try await downloadCoordinator.deleteAllReadDownloads()
            statusMessage = count > 0 ? "Deleted \(count) read chapter(s)." : "No read downloaded chapters found."
            await refresh()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func deleteAll() async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await downloadCoordinator.deleteAllDownloads()
            statusMessage = "Deleted all downloads."
            await refresh()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func dismissError() {
        errorMessage = nil
    }
}
