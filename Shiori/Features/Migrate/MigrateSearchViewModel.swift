import Foundation
import Observation
import ShioriCore
import ShioriExtensions
import ShioriSync

/// Target selection awaiting user confirmation inside the migration sheet.
struct PendingMigrationTarget: Identifiable, Sendable {
    var id: String { "\(source.id):\(dto.url)" }
    let source: MangaSource
    let dto: RemoteMangaDTO
}

/// Multi-extension search ViewModel allowing the user to map a manga to any installed Shiori extension.
@MainActor
@Observable
final class MigrateSearchViewModel {
    let sourceMangaID: Int64
    var query = ""
    var pinnedOnly = false
    var options = MigrationOptions()
    var pendingTarget: PendingMigrationTarget?
    var migrationErrorMessage: String?
    var completedResult: MigrationResult?

    private(set) var sourceManga: Manga?
    private(set) var sources: [MangaSource] = []
    private(set) var rowStates: [String: GlobalSearchRowState] = [:]
    private(set) var isSearching = false
    private(set) var isMigrating = false

    let maxConcurrentSources: Int
    private let mangaRepository: any MangaRepository
    private let sourceRepository: any SourceRepository
    private let migrationService: MangaMigrationService
    private let clientProvider: @Sendable (String) async throws -> any SourceClient
    @ObservationIgnored private var activeSearchTask: Task<Void, Never>?

    convenience init(
        sourceMangaID: Int64,
        maxConcurrentSources: Int = 3,
        mangaRepository: any MangaRepository,
        sourceRepository: any SourceRepository,
        clientRegistry: SourceClientRegistry,
        migrationService: MangaMigrationService
    ) {
        self.init(
            sourceMangaID: sourceMangaID,
            maxConcurrentSources: maxConcurrentSources,
            mangaRepository: mangaRepository,
            sourceRepository: sourceRepository,
            clientProvider: { sourceID in
                try await clientRegistry.client(for: sourceID)
            },
            migrationService: migrationService
        )
    }

    init(
        sourceMangaID: Int64,
        maxConcurrentSources: Int = 3,
        mangaRepository: any MangaRepository,
        sourceRepository: any SourceRepository,
        clientProvider: @escaping @Sendable (String) async throws -> any SourceClient,
        migrationService: MangaMigrationService
    ) {
        self.sourceMangaID = sourceMangaID
        self.maxConcurrentSources = max(1, maxConcurrentSources)
        self.mangaRepository = mangaRepository
        self.sourceRepository = sourceRepository
        self.clientProvider = clientProvider
        self.migrationService = migrationService
    }

    var targetSources: [MangaSource] {
        let online = sources.filter { $0.id != ShioriContract.localSourceID && $0.id != "fixture" }
        return pinnedOnly ? online.filter(\.isPinned) : online
    }

    func loadAndSearch() async {
        sourceManga = try? await mangaRepository.fetchManga(id: sourceMangaID)
        if query.isEmpty, let title = sourceManga?.title {
            query = title
        }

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
        activeSearchTask?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            rowStates = [:]
            isSearching = false
            return
        }

        let targets = targetSources
        rowStates = Dictionary(uniqueKeysWithValues: targets.map { ($0.id, .loading) })
        isSearching = true

        let concurrencyLimit = maxConcurrentSources
        let provider = clientProvider

        activeSearchTask = Task { [weak self] in
            await withTaskGroup(of: (String, GlobalSearchRowState).self) { group in
                var iterator = targets.makeIterator()
                var running = 0

                func enqueueNext() -> Bool {
                    guard !Task.isCancelled, let source = iterator.next() else { return false }
                    running += 1
                    group.addTask {
                        do {
                            let client = try await provider(source.id)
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
            let client = try await clientProvider(sourceID)
            let page = try await client.searchManga(query: trimmed, page: 1, filters: [])
            rowStates[sourceID] = page.entries.isEmpty ? .empty : .results(page.entries)
        } catch let error as SourceError {
            rowStates[sourceID] = .failed(error)
        } catch {
            rowStates[sourceID] = .failed(SourceErrorClassifier.classify(error))
        }
    }

    func cancelSearch() {
        activeSearchTask?.cancel()
        activeSearchTask = nil
        isSearching = false
    }

    func selectTarget(source: MangaSource, dto: RemoteMangaDTO) {
        migrationErrorMessage = nil
        options.mode = .migrate
        pendingTarget = PendingMigrationTarget(source: source, dto: dto)
    }

    func confirmMigration(mode: MigrationMode) async {
        guard let sourceManga, let target = pendingTarget, !isMigrating else { return }
        isMigrating = true
        migrationErrorMessage = nil
        var requested = options
        requested.mode = mode
        defer { isMigrating = false }

        do {
            let result = try await migrationService.migrate(
                sourceManga: sourceManga,
                targetSourceID: target.source.id,
                targetDTO: target.dto,
                options: requested
            )
            pendingTarget = nil
            completedResult = result
        } catch {
            migrationErrorMessage = error.localizedDescription
        }
    }

    func cancelConfirmation() {
        guard !isMigrating else { return }
        migrationErrorMessage = nil
        pendingTarget = nil
    }
}
