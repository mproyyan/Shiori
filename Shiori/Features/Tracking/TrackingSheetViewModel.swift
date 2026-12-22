import Foundation
import Observation
import ShioriCore
import ShioriSync

/// ViewModel backing the per-manga Tracking sheet for binding, editing, and conflict-aware sync.
@MainActor
@Observable
final class TrackingSheetViewModel {
    let mangaID: Int64
    let initialTitle: String

    private(set) var accounts: [TrackerAccount] = []
    private(set) var bindings: [TrackerBinding] = []
    private(set) var searchResults: [TrackerSearchResult] = []
    private(set) var isWorking = false
    var activeSearchService: TrackerServiceID?
    var searchQuery: String
    var pendingConflict: (binding: TrackerBinding, remote: TrackerRemoteEntry)?
    var errorMessage: String?

    private let trackerRepository: any TrackerRepository
    private let coordinator: TrackerSyncCoordinator

    init(
        mangaID: Int64,
        mangaTitle: String,
        trackerRepository: any TrackerRepository,
        coordinator: TrackerSyncCoordinator
    ) {
        self.mangaID = mangaID
        self.initialTitle = mangaTitle
        self.searchQuery = mangaTitle
        self.trackerRepository = trackerRepository
        self.coordinator = coordinator
    }

    func load() async {
        accounts = (try? await trackerRepository.fetchAccounts()) ?? []
        bindings = (try? await trackerRepository.fetchBindings(mangaID: mangaID)) ?? []
    }

    func binding(for service: TrackerServiceID) -> TrackerBinding? {
        bindings.first(where: { $0.serviceID == service })
    }

    func search(service: TrackerServiceID) async {
        activeSearchService = service
        isWorking = true
        defer { isWorking = false }
        do {
            searchResults = try await coordinator.search(serviceID: service, query: searchQuery)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func bind(_ result: TrackerSearchResult) async {
        isWorking = true
        defer { isWorking = false }
        do {
            _ = try await coordinator.bind(mangaID: mangaID, result: result)
            activeSearchService = nil
            searchResults = []
            bindings = try await trackerRepository.fetchBindings(mangaID: mangaID)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func update(_ binding: TrackerBinding) async {
        isWorking = true
        defer { isWorking = false }
        do {
            _ = try await coordinator.updateAndPush(binding: binding)
            bindings = try await trackerRepository.fetchBindings(mangaID: mangaID)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func pullSync(_ binding: TrackerBinding) async {
        isWorking = true
        defer { isWorking = false }
        do {
            let outcome = try await coordinator.pullRemote(binding: binding)
            switch outcome {
            case .upToDate, .applied:
                bindings = try await trackerRepository.fetchBindings(mangaID: mangaID)
            case .conflict(_, let remote):
                pendingConflict = (binding, remote)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func resolveConflict(useRemote: Bool) async {
        guard let conflict = pendingConflict else { return }
        pendingConflict = nil
        var updated = conflict.binding
        if useRemote {
            updated.lastChapterRead = conflict.remote.lastChapterRead
            updated.status = conflict.remote.status
            updated.score = conflict.remote.score
            updated.syncState = .synced
            _ = try? await trackerRepository.upsertBinding(updated)
            bindings = (try? await trackerRepository.fetchBindings(mangaID: mangaID)) ?? bindings
        } else {
            await update(updated)
        }
    }

    func unbind(_ binding: TrackerBinding) async {
        guard let id = binding.id else { return }
        do {
            try await coordinator.unbind(bindingID: id)
            bindings = try await trackerRepository.fetchBindings(mangaID: mangaID)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
