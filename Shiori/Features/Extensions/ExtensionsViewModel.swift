import Foundation
import Observation
import ShioriCore
import ShioriExtensions

/// ViewModel managing extension discovery, grouping (Updates / Installed / Available), filtering, and installs.
@MainActor
@Observable
final class ExtensionsViewModel {
    struct UpdatePair: Identifiable, Sendable {
        let installed: InstalledExtension
        let catalog: CatalogExtensionItem
        var id: String { installed.id }
    }

    struct LanguageGroup: Identifiable, Sendable {
        let lang: String
        let items: [CatalogExtensionItem]
        var id: String { lang }
    }

    private(set) var installedExtensions: [InstalledExtension] = []
    private(set) var catalogItems: [CatalogExtensionItem] = []
    private(set) var busyExtensionIDs: Set<String> = []
    private(set) var isRefreshing = false

    var searchText = ""
    var selectedLanguages: Set<String> = []
    var statusFilter: ExtensionStatusFilter = .all
    /// Invariant: NSFW extensions are hidden by default.
    var showNSFW = false
    var errorMessage: String?

    private let installedRepository: any InstalledExtensionRepository
    private let repoService: ExtensionRepoService
    private let installer: ExtensionInstaller
    private var observationTask: Task<Void, Never>?

    init(
        installedRepository: any InstalledExtensionRepository,
        repoService: ExtensionRepoService,
        installer: ExtensionInstaller
    ) {
        self.installedRepository = installedRepository
        self.repoService = repoService
        self.installer = installer
    }

    var availableLanguages: [String] {
        let installedLangs = installedExtensions.map(\.lang)
        let catalogLangs = catalogItems.map { $0.manifest.lang }
        return Array(Set(installedLangs + catalogLangs)).sorted()
    }

    var updatesAvailable: [UpdatePair] {
        guard statusFilter != .notInstalled else { return [] }
        let catalogByID = Dictionary(uniqueKeysWithValues: catalogItems.map { ($0.manifest.id, $0) })
        return installedExtensions.compactMap { installed in
            guard let candidate = catalogByID[installed.id],
                  candidate.manifest.versionCode > installed.versionCode else {
                return nil
            }
            guard matchesFilters(
                name: candidate.manifest.name,
                id: candidate.manifest.id,
                lang: candidate.manifest.lang,
                baseURL: candidate.manifest.baseURL,
                isNSFW: candidate.manifest.nsfw
            ) else {
                return nil
            }
            return UpdatePair(installed: installed, catalog: candidate)
        }
    }

    var filteredInstalled: [InstalledExtension] {
        guard statusFilter != .notInstalled else { return [] }
        return installedExtensions.filter { ext in
            matchesFilters(
                name: ext.name,
                id: ext.id,
                lang: ext.lang,
                baseURL: ext.baseURL ?? "",
                isNSFW: ext.isNSFW
            )
        }
    }

    var availableByLanguage: [LanguageGroup] {
        guard statusFilter != .installed else { return [] }
        let installedIDs = Set(installedExtensions.map(\.id))
        let filtered = catalogItems.filter { item in
            guard !installedIDs.contains(item.manifest.id) else { return false }
            return matchesFilters(
                name: item.manifest.name,
                id: item.manifest.id,
                lang: item.manifest.lang,
                baseURL: item.manifest.baseURL,
                isNSFW: item.manifest.nsfw
            )
        }

        let grouped = Dictionary(grouping: filtered) { $0.manifest.lang }
        return grouped.keys.sorted().map { lang in
            LanguageGroup(lang: lang, items: grouped[lang] ?? [])
        }
    }

    func startObserving() {
        guard observationTask == nil else { return }
        observationTask = Task { [weak self] in
            guard let self else { return }
            do {
                for try await snapshot in installedRepository.observeInstalledExtensions() {
                    if Task.isCancelled { break }
                    self.installedExtensions = snapshot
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

    func loadCachedCatalog() async {
        do {
            catalogItems = try await repoService.loadCachedCatalog()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func refreshCatalog() async {
        isRefreshing = true
        defer { isRefreshing = false }

        let result = await repoService.refreshAllRepositories()
        catalogItems = result.items
        if let firstError = result.errors.values.first {
            errorMessage = firstError
        }
    }

    func installOrUpdate(_ item: CatalogExtensionItem) async {
        busyExtensionIDs.insert(item.manifest.id)
        defer { busyExtensionIDs.remove(item.manifest.id) }

        do {
            _ = try await installer.installOrUpdate(item)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func updateAll() async {
        let targets = updatesAvailable.map(\.catalog).filter(\.isCompatible)
        for item in targets {
            await installOrUpdate(item)
        }
    }

    func dismissError() {
        errorMessage = nil
    }

    private func matchesFilters(
        name: String,
        id: String,
        lang: String,
        baseURL: String,
        isNSFW: Bool
    ) -> Bool {
        if isNSFW && !showNSFW {
            return false
        }
        if !selectedLanguages.isEmpty && !selectedLanguages.contains(lang) {
            return false
        }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            let matchesName = name.localizedCaseInsensitiveContains(query)
            let matchesID = id.localizedCaseInsensitiveContains(query)
            let matchesURL = baseURL.localizedCaseInsensitiveContains(query)
            if !matchesName && !matchesID && !matchesURL {
                return false
            }
        }
        return true
    }
}
