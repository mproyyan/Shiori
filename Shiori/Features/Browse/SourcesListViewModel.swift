import Foundation
import Observation
import ShioriCore
import ShioriExtensions

/// ViewModel backing the Browse → Sources list with pinning and passive health badges.
@MainActor
@Observable
final class SourcesListViewModel {
    struct LanguageGroup: Identifiable, Sendable {
        let lang: String
        let sources: [MangaSource]
        var id: String { lang }
    }

    private(set) var sources: [MangaSource] = []
    private(set) var healthBySourceID: [String: SourceHealthStatus] = [:]
    var errorMessage: String?

    private let sourceRepository: any SourceRepository
    private let clientRegistry: SourceClientRegistry
    @ObservationIgnored private var observationTask: Task<Void, Never>?

    init(
        sourceRepository: any SourceRepository,
        clientRegistry: SourceClientRegistry
    ) {
        self.sourceRepository = sourceRepository
        self.clientRegistry = clientRegistry
    }

    var onlineSources: [MangaSource] {
        sources.filter { $0.id != ShioriContract.localSourceID && $0.id != "fixture" }
    }

    var pinnedSources: [MangaSource] {
        onlineSources.filter(\.isPinned)
    }

    var groupedByLanguage: [LanguageGroup] {
        let unpinned = onlineSources.filter { !$0.isPinned }
        let grouped = Dictionary(grouping: unpinned, by: \.lang)
        return grouped.keys.sorted().map { lang in
            LanguageGroup(lang: lang, sources: grouped[lang] ?? [])
        }
    }

    func startObserving() {
        guard observationTask == nil else { return }
        observationTask = Task { [weak self] in
            guard let self else { return }
            do {
                for try await snapshot in sourceRepository.observeSources(includeDisabled: false) {
                    if Task.isCancelled { break }
                    self.sources = snapshot
                    self.healthBySourceID = await clientRegistry.allHealthStatuses()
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

    func refreshHealth() async {
        healthBySourceID = await clientRegistry.allHealthStatuses()
    }

    func togglePinned(_ source: MangaSource) async {
        do {
            try await sourceRepository.setPinned(sourceID: source.id, isPinned: !source.isPinned)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
