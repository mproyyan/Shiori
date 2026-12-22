import Foundation
import Observation
import ShioriCore

/// ViewModel listing library sources grouped by unmapped/disabled status for migration.
@MainActor
@Observable
final class MigrateSourcesViewModel {
    private(set) var sources: [MigrationSourceSummary] = []
    private(set) var isLoaded = false
    var errorMessage: String?

    private let migrationRepository: any MigrationRepository
    @ObservationIgnored private var observationTask: Task<Void, Never>?

    var unmappedSources: [MigrationSourceSummary] {
        sources.filter(\.isUnmapped)
    }

    var mappedSources: [MigrationSourceSummary] {
        sources.filter { !$0.isUnmapped }
    }

    init(migrationRepository: any MigrationRepository) {
        self.migrationRepository = migrationRepository
    }

    func startObserving() {
        guard observationTask == nil else { return }
        observationTask = Task { [weak self] in
            guard let self else { return }
            do {
                for try await batch in migrationRepository.observeMigrationSources() {
                    if Task.isCancelled { break }
                    self.sources = batch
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
