import Foundation
import ShioriCore
import ShioriJSRuntime

/// Manages user-added extension repositories, conditional index fetching, caching, and catalog resolution.
public actor ExtensionRepoService {
    public let repoRepository: any ExtensionRepoRepository
    public let installedRepository: any InstalledExtensionRepository
    public let storagePaths: ExtensionStoragePaths
    public let hostAppVersion: SemanticVersion
    public let hostAPIVersion: SemanticVersion
    private let urlValidator: URLValidator
    private let urlSession: URLSession

    public init(
        repoRepository: any ExtensionRepoRepository,
        installedRepository: any InstalledExtensionRepository,
        storagePaths: ExtensionStoragePaths = .makeDefault(),
        hostAppVersion: SemanticVersion = SemanticVersion(major: 1, minor: 0, patch: 0),
        hostAPIVersion: SemanticVersion = SemanticVersion(major: 1, minor: 0, patch: 0),
        urlValidator: URLValidator = URLValidator(allowInsecureHTTP: false, resolveDNS: true),
        urlSession: URLSession = .shared
    ) {
        self.repoRepository = repoRepository
        self.installedRepository = installedRepository
        self.storagePaths = storagePaths
        self.hostAppVersion = hostAppVersion
        self.hostAPIVersion = hostAPIVersion
        self.urlValidator = urlValidator
        self.urlSession = urlSession
    }

    public func addRepository(urlString: String) async throws -> (repo: ExtensionRepo, items: [CatalogExtensionItem]) {
        let normalizedURL = try validateRepoURL(urlString)
        let canonical = normalizedURL.absoluteString

        if try await repoRepository.fetchRepo(url: canonical) != nil {
            throw ExtensionError.duplicateRepo(canonical)
        }

        let (data, etag) = try await fetchIndexBytes(url: normalizedURL, etag: nil)
        guard let data else {
            throw ExtensionError.networkFailure("Repository returned an empty response.")
        }

        let index = try decodeAndValidateIndex(data: data, repoURL: normalizedURL)

        let draft = ExtensionRepo(
            url: canonical,
            name: index.name,
            description: index.description,
            websiteURL: index.website,
            issueURL: index.issueURL,
            signingKey: nil,
            lastFetchedAt: Date(),
            lastError: nil,
            extensionCount: index.extensions.count,
            isEnabled: true,
            etag: etag
        )
        let savedRepo = try await repoRepository.upsertRepo(draft)
        if let repoID = savedRepo.id {
            try saveCachedIndex(data: data, repoID: repoID)
        }

        let items = try buildCatalogItems(from: index, repo: savedRepo, repoURL: normalizedURL)
        return (savedRepo, items)
    }

    public func refreshRepository(id: Int64) async throws -> [CatalogExtensionItem] {
        guard var repo = try await repoRepository.fetchRepo(id: id) else {
            throw ExtensionError.notFound("Repository \(id) not found.")
        }

        do {
            let repoURL = try validateRepoURL(repo.url)
            let (data, etag) = try await fetchIndexBytes(url: repoURL, etag: repo.etag)

            if let data {
                let index = try decodeAndValidateIndex(data: data, repoURL: repoURL)
                try saveCachedIndex(data: data, repoID: id)

                repo.name = index.name
                repo.description = index.description
                repo.websiteURL = index.website
                repo.issueURL = index.issueURL
                repo.extensionCount = index.extensions.count
                repo.lastFetchedAt = Date()
                repo.lastError = nil
                repo.etag = etag ?? repo.etag
                let saved = try await repoRepository.upsertRepo(repo)
                return try buildCatalogItems(from: index, repo: saved, repoURL: repoURL)
            } else {
                // HTTP 304 Not Modified — reuse cached index JSON.
                repo.lastFetchedAt = Date()
                repo.lastError = nil
                let saved = try await repoRepository.upsertRepo(repo)
                return try loadCachedItems(for: saved)
            }
        } catch {
            repo.lastError = error.localizedDescription
            _ = try? await repoRepository.upsertRepo(repo)
            throw error
        }
    }

    public func refreshAllRepositories() async -> (items: [CatalogExtensionItem], errors: [Int64: String]) {
        guard let repos = try? await repoRepository.fetchRepos() else {
            return ([], [:])
        }

        var collected: [CatalogExtensionItem] = []
        var errors: [Int64: String] = [:]

        for repo in repos where repo.isEnabled {
            guard let id = repo.id else { continue }
            do {
                let repoItems = try await refreshRepository(id: id)
                collected.append(contentsOf: repoItems)
            } catch {
                errors[id] = error.localizedDescription
                if let cached = try? loadCachedItems(for: repo) {
                    collected.append(contentsOf: cached)
                }
            }
        }

        return (Self.deduplicateCatalog(collected), errors)
    }

    public func loadCachedCatalog() async throws -> [CatalogExtensionItem] {
        let repos = try await repoRepository.fetchRepos()
        var collected: [CatalogExtensionItem] = []
        for repo in repos where repo.isEnabled {
            if let items = try? loadCachedItems(for: repo) {
                collected.append(contentsOf: items)
            }
        }
        return Self.deduplicateCatalog(collected)
    }

    public func removeRepository(
        id: Int64,
        uninstallExtensions: Bool,
        installer: ExtensionInstaller? = nil
    ) async throws {
        if uninstallExtensions, let installer {
            let installed = try await installedRepository.fetchInstalledExtensions()
            for ext in installed where ext.repoID == id {
                try await installer.uninstall(extensionID: ext.id)
            }
        }

        let cacheURL = storagePaths.cachedIndexURL(forRepoID: id)
        try? FileManager.default.removeItem(at: cacheURL)
        try await repoRepository.deleteRepo(id: id)
    }

    // MARK: - Validation & Parsing Helpers

    public func validateRepoURL(_ urlString: String) throws -> URL {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ExtensionError.invalidRepoURL("URL must not be empty.")
        }
        guard let url = URL(string: trimmed) else {
            throw ExtensionError.invalidRepoURL("Malformed URL '\(trimmed)'.")
        }
        guard url.scheme?.lowercased() == "https" else {
            throw ExtensionError.invalidRepoURL("Repository URL must use HTTPS.")
        }
        do {
            try urlValidator.validate(url)
        } catch {
            throw ExtensionError.invalidRepoURL(error.localizedDescription)
        }
        return url
    }

    private func fetchIndexBytes(url: URL, etag: String?) async throws -> (Data?, String?) {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 20.0
        request.cachePolicy = .reloadIgnoringLocalCacheData
        if let etag, !etag.isEmpty {
            request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await urlSession.data(for: request)
        } catch {
            throw ExtensionError.networkFailure(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw ExtensionError.networkFailure("Invalid HTTP response from repository.")
        }

        if http.statusCode == 304 {
            return (nil, http.value(forHTTPHeaderField: "ETag"))
        }

        guard (200...299).contains(http.statusCode) else {
            throw ExtensionError.networkFailure("HTTP \(http.statusCode) while fetching repository index.")
        }

        return (data, http.value(forHTTPHeaderField: "ETag"))
    }

    private func decodeAndValidateIndex(data: Data, repoURL: URL) throws -> ExtensionRepoIndexDTO {
        let index: ExtensionRepoIndexDTO
        do {
            index = try JSONDecoder().decode(ExtensionRepoIndexDTO.self, from: data)
        } catch {
            throw ExtensionError.invalidIndexSchema(error.localizedDescription)
        }

        guard index.indexVersion == 1 else {
            throw ExtensionError.unsupportedIndexVersion(index.indexVersion)
        }
        guard !index.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ExtensionError.invalidIndexSchema("Repository 'name' must not be empty.")
        }

        for manifest in index.extensions {
            guard let entry = manifest.entry, !entry.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw ExtensionError.missingArtifactField(extensionID: manifest.id, field: "entry")
            }
            guard let sha256 = manifest.sha256, Self.isValidSHA256(sha256) else {
                throw ExtensionError.invalidIndexSchema("Extension '\(manifest.id)' has an invalid sha256 digest.")
            }
            _ = try resolveArtifactURL(entry, relativeTo: repoURL, extensionID: manifest.id, field: "entry")
            if let iconURL = manifest.iconURL, !iconURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                _ = try resolveArtifactURL(iconURL, relativeTo: repoURL, extensionID: manifest.id, field: "iconUrl")
            }
        }

        return index
    }

    private func buildCatalogItems(
        from index: ExtensionRepoIndexDTO,
        repo: ExtensionRepo,
        repoURL: URL
    ) throws -> [CatalogExtensionItem] {
        guard let repoID = repo.id else { return [] }
        return try index.extensions.map { manifest in
            let entry = manifest.entry ?? ""
            let bundleURL = try resolveArtifactURL(entry, relativeTo: repoURL, extensionID: manifest.id, field: "entry")
            let iconURL: URL?
            if let rawIcon = manifest.iconURL, !rawIcon.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                iconURL = try resolveArtifactURL(rawIcon, relativeTo: repoURL, extensionID: manifest.id, field: "iconUrl")
            } else {
                iconURL = nil
            }

            let compatibility = evaluateCompatibility(manifest: manifest)
            return CatalogExtensionItem(
                manifest: manifest,
                repoID: repoID,
                repoName: index.name,
                repoURL: repo.url,
                repoIssueURL: index.issueURL,
                resolvedBundleURL: bundleURL,
                resolvedIconURL: iconURL,
                isCompatible: compatibility.isCompatible,
                incompatibilityReason: compatibility.reason
            )
        }
    }

    private func evaluateCompatibility(manifest: ExtensionManifestDTO) -> (isCompatible: Bool, reason: String?) {
        do {
            try ExtensionAPIVersionValidator.validate(manifest: manifest, hostAPIVersion: hostAPIVersion)
        } catch {
            return (false, error.localizedDescription)
        }

        guard let minApp = SemanticVersion.parse(manifest.minAppVersion) else {
            return (false, "Invalid minAppVersion '\(manifest.minAppVersion)'.")
        }
        guard minApp <= hostAppVersion else {
            return (false, "Requires Shiori \(manifest.minAppVersion)+ (current \(hostAppVersion)).")
        }

        return (true, nil)
    }

    private func resolveArtifactURL(
        _ rawPath: String,
        relativeTo repoURL: URL,
        extensionID: String,
        field: String
    ) throws -> URL {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.contains("\\") {
            throw ExtensionError.invalidIndexSchema("Extension '\(extensionID)' field '\(field)' contains invalid backslash.")
        }

        let isAbsolute = trimmed.lowercased().hasPrefix("https://") || trimmed.lowercased().hasPrefix("http://")
        if isAbsolute {
            guard let absolute = URL(string: trimmed) else {
                throw ExtensionError.invalidIndexSchema("Malformed URL for '\(extensionID).\(field)'.")
            }
            guard absolute.scheme?.lowercased() == "https" else {
                throw ExtensionError.invalidIndexSchema("Artifact URL for '\(extensionID).\(field)' must use HTTPS.")
            }
            do {
                try urlValidator.validate(absolute)
            } catch {
                throw ExtensionError.invalidIndexSchema(error.localizedDescription)
            }
            return absolute
        }

        let segments = trimmed.split(separator: "/")
        if segments.contains("..") || trimmed.hasPrefix("/") {
            throw ExtensionError.invalidIndexSchema("Path traversal rejected in '\(extensionID).\(field)'.")
        }

        let baseDir = repoURL.deletingLastPathComponent()
        guard let resolved = URL(string: trimmed, relativeTo: baseDir)?.absoluteURL else {
            throw ExtensionError.invalidIndexSchema("Could not resolve '\(trimmed)' relative to repository URL.")
        }

        let basePath = baseDir.path.hasSuffix("/") ? baseDir.path : "\(baseDir.path)/"
        guard resolved.path.hasPrefix(basePath) else {
            throw ExtensionError.invalidIndexSchema("Resolved path escapes repository base directory in '\(extensionID).\(field)'.")
        }

        do {
            try urlValidator.validate(resolved)
        } catch {
            throw ExtensionError.invalidIndexSchema(error.localizedDescription)
        }

        return resolved
    }

    private func loadCachedItems(for repo: ExtensionRepo) throws -> [CatalogExtensionItem] {
        guard let repoID = repo.id else { return [] }
        let cacheURL = storagePaths.cachedIndexURL(forRepoID: repoID)
        let data = try Data(contentsOf: cacheURL)
        let repoURL = try validateRepoURL(repo.url)
        let index = try decodeAndValidateIndex(data: data, repoURL: repoURL)
        return try buildCatalogItems(from: index, repo: repo, repoURL: repoURL)
    }

    private func saveCachedIndex(data: Data, repoID: Int64) throws {
        try storagePaths.prepareDirectories()
        let cacheURL = storagePaths.cachedIndexURL(forRepoID: repoID)
        try data.write(to: cacheURL, options: .atomic)
    }

    private static func isValidSHA256(_ value: String) -> Bool {
        guard value.count == 64 else { return false }
        return value.unicodeScalars.allSatisfy { scalar in
            (scalar.value >= 48 && scalar.value <= 57)   // 0-9
                || (scalar.value >= 65 && scalar.value <= 70)  // A-F
                || (scalar.value >= 97 && scalar.value <= 102) // a-f
        }
    }

    private static func deduplicateCatalog(_ items: [CatalogExtensionItem]) -> [CatalogExtensionItem] {
        var bestByExtensionID: [String: CatalogExtensionItem] = [:]
        for item in items {
            let key = item.manifest.id
            if let existing = bestByExtensionID[key] {
                if item.manifest.versionCode > existing.manifest.versionCode {
                    bestByExtensionID[key] = item
                }
            } else {
                bestByExtensionID[key] = item
            }
        }
        return bestByExtensionID.values.sorted {
            if $0.manifest.lang != $1.manifest.lang {
                return $0.manifest.lang < $1.manifest.lang
            }
            return $0.manifest.name.localizedCaseInsensitiveCompare($1.manifest.name) == .orderedAscending
        }
    }
}
