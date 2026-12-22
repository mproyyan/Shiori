import Foundation
import Observation
import ShioriCore

/// ViewModel listing all favorited manga under a chosen source ready to migrate.
@MainActor
@Observable
final class MigrateSourceMangaViewModel {
    let sourceID: String
    private(set) var sourceName: String
    private(set) var mangaItems: [LibraryMangaSummary] = []
    private(set) var isLoaded = false
    var errorMessage: String?

    private let migrationRepository: any MigrationRepository
    private let sourceRepository: any SourceRepository
    @ObservationIgnored private var observationTask: Task<Void, Never>?

    init(
        sourceID: String,
        migrationRepository: any MigrationRepository,
        sourceRepository: any SourceRepository
    ) {
        self.sourceID = sourceID
        self.sourceName = sourceID
        self.migrationRepository = migrationRepository
        self.sourceRepository = sourceRepository
    }

    func startObserving() {
        guard observationTask == nil else { return }
        observationTask = Task { [weak self] in
            guard let self else { return }
            if let source = try? await sourceRepository.fetchSource(id: sourceID) {
                self.sourceName = source.name
            }
            do {
                for try await batch in migrationRepository.observeFavoritedManga(forSourceID: sourceID) {
                    if Task.isCancelled { break }
                    self.mangaItems = batch
                    self.isLoaded = true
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

    func stopObserving() {
        observationTask?.cancel()
        observationTask = nil
    }
}
