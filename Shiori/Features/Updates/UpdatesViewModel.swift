import Foundation
import Observation
import ShioriCore
import ShioriSync

/// ViewModel backing the Updates tab with chronological grouping and Smart Library Update progress.
@MainActor
@Observable
final class UpdatesViewModel {
    private(set) var entries: [UpdateEntry] = []
    private(set) var isUpdating = false
    private(set) var progress: LibraryUpdateProgress?
    var statusBanner: String?
    var errorMessage: String?

    private let trackerRepository: any TrackerRepository
    private let chapterRepository: any ChapterRepository
    private let libraryUpdater: LibraryUpdater?
    private let settingsStore: any AppSettingsStore
    @ObservationIgnored private var observationTask: Task<Void, Never>?
    @ObservationIgnored private var updateTask: Task<Void, Never>?

    init(
        trackerRepository: any TrackerRepository,
        chapterRepository: any ChapterRepository,
        libraryUpdater: LibraryUpdater? = nil,
        settingsStore: any AppSettingsStore
    ) {
        self.trackerRepository = trackerRepository
        self.chapterRepository = chapterRepository
        self.libraryUpdater = libraryUpdater
        self.settingsStore = settingsStore
    }

    var sections: [UpdateDaySection] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: entries) { entry -> String in
            if calendar.isDateInToday(entry.dateFetched) {
                return "0_today"
            } else if calendar.isDateInYesterday(entry.dateFetched) {
                return "1_yesterday"
            } else {
                return "2_earlier"
            }
        }
        let orderedKeys = ["0_today", "1_yesterday", "2_earlier"]
        return orderedKeys.compactMap { key in
            guard let items = grouped[key], !items.isEmpty else { return nil }
            let title = switch key {
            case "0_today": String(localized: "Today")
            case "1_yesterday": String(localized: "Yesterday")
            default: String(localized: "Earlier")
            }
            return UpdateDaySection(id: key, title: title, entries: items)
        }
    }

    func startObserving() {
        guard observationTask == nil else { return }
        observationTask = Task { [weak self] in
            guard let self else { return }
            do {
                for try await batch in trackerRepository.observeRecentUpdates(limit: 200) {
                    if Task.isCancelled { break }
                    self.entries = batch
                }
            } catch {
                if !Task.isCancelled {
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }

    func stopObserving() {
        observationTask?.cancel()
        observationTask = nil
    }

    func runSmartUpdate() async {
        guard let libraryUpdater, !isUpdating else { return }
        isUpdating = true
        statusBanner = nil
        progress = nil

        let settings = settingsStore.loadSettings().syncSettings
        let task = Task { [weak self] in
            guard let weakSelf = self else { return }
            let summary = await libraryUpdater.updateLibrary(settings: settings) { snapshot in
                Task { @MainActor [weak weakSelf] in
                    weakSelf?.progress = snapshot
                }
            }
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.isUpdating = false
                self.progress = nil
                if summary.wasCancelled {
                    self.statusBanner = String(localized: "Update cancelled.")
                } else if summary.newChaptersCount > 0 {
                    self.statusBanner = String(localized: "Found \(summary.newChaptersCount) new chapter(s) across \(summary.updatedMangaCount) manga.")
                } else {
                    self.statusBanner = String(localized: "Library is up to date.")
                }
            }
        }
        updateTask = task
        await task.value
    }

    func cancelUpdate() {
        updateTask?.cancel()
    }

    func toggleRead(_ entry: UpdateEntry) async {
        do {
            try await chapterRepository.setRead(chapterIDs: [entry.chapterID], isRead: !entry.isRead)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
