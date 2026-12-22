import Foundation
import Observation
import ShioriCore
import ShioriExtensions

/// Concurrent multi-source search ViewModel capped at `maxConcurrentSources` with task cancellation.
@MainActor
@Observable
final class GlobalSearchViewModel {
    var query: String
    var pinnedOnly = false
    private(set) var sources: [MangaSource] = []
    private(set) var rowStates: [String: GlobalSearchRowState] = [:]
    private(set) var isSearching = false

    let maxConcurrentSources: Int
    private let sourceRepository: any SourceRepository
    private let mangaRepository: any MangaRepository
    private let clientRegistry: SourceClientRegistry
    @ObservationIgnored private var activeSearchTask: Task<Void, Never>?
    @ObservationIgnored private var debounceTask: Task<Void, Never>?

    init(
        initialQuery: String = "",
        maxConcurrentSources: Int = 3,
        sourceRepository: any SourceRepository,
        mangaRepository: any MangaRepository,
        clientRegistry: SourceClientRegistry
    ) {
        self.query = initialQuery
        self.maxConcurrentSources = max(1, maxConcurrentSources)
        self.sourceRepository = sourceRepository
        self.mangaRepository = mangaRepository
        self.clientRegistry = clientRegistry
    }

    var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var isQueryActive: Bool {
        !trimmedQuery.isEmpty
    }

    var targetSources: [MangaSource] {
        let online = sources.filter { $0.id != ShioriContract.localSourceID && $0.id != "fixture" }
        return pinnedOnly ? online.filter(\.isPinned) : online
    }

    func updateSources(_ snapshot: [MangaSource]) {
        sources = snapshot
    }

    func handleQueryChanged(debounceMilliseconds: Int = 500) {
        debounceTask?.cancel()
        debounceTask = nil

        let trimmed = trimmedQuery
        guard !trimmed.isEmpty else {
            cancelSearch()
            rowStates = [:]
            return
        }

        guard trimmed.count >= 2 else { return }
        debounceTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(debounceMilliseconds))
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            self.startSearch()
        }
    }

    func handlePinnedOnlyChanged() {
        if isQueryActive {
            startSearch()
        }
    }

    func loadSources() async {
        do {
            for try await snapshot in sourceRepository.observeSources(includeDisabled: false) {
                sources = snapshot
                break
            }
        } catch {
            sources = []
        }
        if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            startSearch()
        }
    }

    func startSearch() {
        debounceTask?.cancel()
        debounceTask = nil
        activeSearchTask?.cancel()
        let trimmed = trimmedQuery
        guard !trimmed.isEmpty else {
            rowStates = [:]
            isSearching = false
            return
        }

        let targets = targetSources
        rowStates = Dictionary(uniqueKeysWithValues: targets.map { ($0.id, .loading) })
        isSearching = true

        let concurrencyLimit = maxConcurrentSources
        let registry = clientRegistry

        activeSearchTask = Task { [weak self] in
            await withTaskGroup(of: (String, GlobalSearchRowState).self) { group in
                var iterator = targets.makeIterator()
                var running = 0

                func enqueueNext() -> Bool {
                    guard !Task.isCancelled, let source = iterator.next() else { return false }
                    running += 1
                    group.addTask {
                        do {
                            let client = try await registry.client(for: source.id)
                            let page = try await client.searchManga(query: trimmed, page: 1, filters: [])
                            return (source.id, page.entries.isEmpty ? .empty : .results(page.entries))
                        } catch let error as SourceError {
                            return (source.id, .failed(error))
                        } catch {
                            return (source.id, .failed(SourceErrorClassifier.classify(error)))
                        }
                    }
                    return true
                }

                while running < concurrencyLimit, enqueueNext() {}

                for await (sourceID, state) in group {
                    running -= 1
                    if Task.isCancelled { break }
                    self?.rowStates[sourceID] = state
                    _ = enqueueNext()
                }
            }

            if let self, !Task.isCancelled {
                self.isSearching = false
            }
        }
    }

    func retry(sourceID: String) async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        rowStates[sourceID] = .loading
        do {
            let client = try await clientRegistry.client(for: sourceID)
            let page = try await client.searchManga(query: trimmed, page: 1, filters: [])
            rowStates[sourceID] = page.entries.isEmpty ? .empty : .results(page.entries)
        } catch let error as SourceError {
            rowStates[sourceID] = .failed(error)
        } catch {
            rowStates[sourceID] = .failed(SourceErrorClassifier.classify(error))
        }
    }

    func cancelSearch() {
        debounceTask?.cancel()
        debounceTask = nil
        activeSearchTask?.cancel()
        activeSearchTask = nil
        isSearching = false
    }

    func selectManga(sourceID: String, dto: RemoteMangaDTO) async -> Int64? {
        let preview = Manga(
            sourceID: sourceID,
            url: dto.url,
            title: dto.title,
            altTitles: dto.altTitles ?? [],
            author: dto.author,
            artist: dto.artist,
            description: dto.description,
            genres: dto.genres ?? [],
            status: dto.status?.domainStatus ?? .unknown,
            thumbnailURL: dto.thumbnailURL,
            isFavorite: false,
            lastViewedAt: .now
        )
        return try? await mangaRepository.upsertManga(preview).id
    }
}
