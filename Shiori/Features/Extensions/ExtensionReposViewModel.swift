import Foundation
import Observation
import ShioriCore
import ShioriExtensions

/// ViewModel managing user-added extension repositories, trust gating, refresh, and removal.
@MainActor
@Observable
final class ExtensionReposViewModel {
    private(set) var repos: [ExtensionRepo] = []
    private(set) var isWorking = false
    var newRepoURL = ""
    var isShowingAddSheet = false
    var isShowingTrustConfirmation = false
    var repoPendingRemoval: ExtensionRepo?
    var errorMessage: String?

    private let repoRepository: any ExtensionRepoRepository
    private let repoService: ExtensionRepoService
    private let installer: ExtensionInstaller
    private var observationTask: Task<Void, Never>?

    init(
        repoRepository: any ExtensionRepoRepository,
        repoService: ExtensionRepoService,
        installer: ExtensionInstaller
    ) {
        self.repoRepository = repoRepository
        self.repoService = repoService
        self.installer = installer
    }

    func startObserving() {
        guard observationTask == nil else { return }
        observationTask = Task { [weak self] in
            guard let self else { return }
            do {
                for try await snapshot in repoRepository.observeRepos() {
                    if Task.isCancelled { break }
                    self.repos = snapshot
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

    func requestAddRepository() async {
        do {
            _ = try await repoService.validateRepoURL(newRepoURL)
            errorMessage = nil
            isShowingTrustConfirmation = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func confirmAddRepository() async {
        let candidate = newRepoURL
        isShowingTrustConfirmation = false
        isWorking = true
        defer { isWorking = false }

        do {
            _ = try await repoService.addRepository(urlString: candidate)
            newRepoURL = ""
            isShowingAddSheet = false
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func refreshAll() async {
        isWorking = true
        defer { isWorking = false }

        let result = await repoService.refreshAllRepositories()
        if let firstError = result.errors.values.first {
            errorMessage = firstError
        }
    }

    func removeRepository(_ repo: ExtensionRepo, uninstallExtensions: Bool) async {
        guard let id = repo.id else { return }
        repoPendingRemoval = nil
        isWorking = true
        defer { isWorking = false }

        do {
            try await repoService.removeRepository(
                id: id,
                uninstallExtensions: uninstallExtensions,
                installer: installer
            )
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func dismissError() {
        errorMessage = nil
    }
}
