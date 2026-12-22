import Foundation
import Observation
import ShioriCore
import ShioriSync

/// ViewModel running off-main duplicate detection and managing ignore, remove, and merge review actions.
@MainActor
@Observable
final class DuplicateFinderViewModel {
    private(set) var candidates: [DuplicateCandidate] = []
    private(set) var isScanning = false
    var statusMessage: String?
    var errorMessage: String?

    private let mangaRepository: any MangaRepository
    private let chapterRepository: any ChapterRepository
    private let trackerRepository: any TrackerRepository

    init(
        mangaRepository: any MangaRepository,
        chapterRepository: any ChapterRepository,
        trackerRepository: any TrackerRepository
    ) {
        self.mangaRepository = mangaRepository
        self.chapterRepository = chapterRepository
        self.trackerRepository = trackerRepository
    }

    func scan() async {
        isScanning = true
        defer { isScanning = false }

        do {
            var librarySummaries: [LibraryMangaSummary] = []
            for try await snapshot in mangaRepository.observeLibrary(query: LibraryQuery()) {
                librarySummaries = snapshot
                break
            }

            var mangaList: [Manga] = []
            var stats: [Int64: (total: Int, read: Int)] = [:]
            for summary in librarySummaries {
                if let manga = try await mangaRepository.fetchManga(id: summary.id) {
                    mangaList.append(manga)
                    stats[summary.id] = (summary.totalChapters, max(0, summary.totalChapters - summary.unreadCount))
                }
            }

            let bindings = try await trackerRepository.fetchAllBindings()
            let ignored = try await trackerRepository.fetchIgnoredDuplicatePairs()

            candidates = await Task.detached(priority: .userInitiated) {
                DuplicateDetector.findDuplicates(
                    manga: mangaList,
                    bindings: bindings,
                    chapterStats: stats,
                    ignoredPairs: ignored
                )
            }.value
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func ignore(_ candidate: DuplicateCandidate) async {
        guard let idA = candidate.mangaA.id, let idB = candidate.mangaB.id else { return }
        do {
            try await trackerRepository.ignoreDuplicatePair(mangaIDA: idA, mangaIDB: idB)
            candidates.removeAll(where: { $0.id == candidate.id })
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func merge(_ candidate: DuplicateCandidate, keepPrimaryA: Bool) async {
        guard let primaryID = keepPrimaryA ? candidate.mangaA.id : candidate.mangaB.id,
              let secondaryID = keepPrimaryA ? candidate.mangaB.id : candidate.mangaA.id else {
            return
        }
        do {
            try await trackerRepository.mergeDuplicateManga(primaryID: primaryID, secondaryID: secondaryID)
            candidates.removeAll(where: { $0.id == candidate.id })
            statusMessage = String(localized: "Merged progress, categories, and trackers.")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func removeFromLibrary(mangaID: Int64?, candidateID: String) async {
        guard let mangaID else { return }
        do {
            try await mangaRepository.setFavorite(mangaID: mangaID, isFavorite: false, categoryIDs: nil)
            candidates.removeAll(where: { $0.id == candidateID })
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
