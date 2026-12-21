import CryptoKit
import Foundation
import ShioriCore
import ShioriJSRuntime

/// Performs SHA-256-verified, dry-run-checked atomic extension installs, updates with rollback, and lifecycle syncing.
public actor ExtensionInstaller {
    public let installedRepository: any InstalledExtensionRepository
    public let runtimeManager: JSRuntimeManager
    public let storagePaths: ExtensionStoragePaths
    public let hostAppVersion: SemanticVersion
    public let hostAPIVersion: SemanticVersion
    public let maxBundleBytes: Int
    private let cookieStore: SourceCookieStore?
    private let urlValidator: URLValidator
    private let urlSession: URLSession

    public init(
        installedRepository: any InstalledExtensionRepository,
        runtimeManager: JSRuntimeManager,
        storagePaths: ExtensionStoragePaths = .makeDefault(),
        hostAppVersion: SemanticVersion = SemanticVersion(major: 1, minor: 0, patch: 0),
        hostAPIVersion: SemanticVersion = SemanticVersion(major: 1, minor: 0, patch: 0),
        maxBundleBytes: Int = 512 * 1024,
        cookieStore: SourceCookieStore? = nil,
        urlValidator: URLValidator = URLValidator(allowInsecureHTTP: false, resolveDNS: true),
        urlSession: URLSession = .shared
    ) {
        self.installedRepository = installedRepository
        self.runtimeManager = runtimeManager
        self.storagePaths = storagePaths
        self.hostAppVersion = hostAppVersion
        self.hostAPIVersion = hostAPIVersion
        self.maxBundleBytes = max(1, maxBundleBytes)
        self.cookieStore = cookieStore
        self.urlValidator = urlValidator
        self.urlSession = urlSession
    }

    /// Cleans up leftover staging directories and restores any interrupted backup swap.
    public func cleanupOrphanStagingAndBackups() {
        let fm = FileManager.default
        if let stagingEntries = try? fm.contentsOfDirectory(at: storagePaths.stagingRoot, includingPropertiesForKeys: nil) {
            for entry in stagingEntries {
                try? fm.removeItem(at: entry)
            }
        }
        if let backupEntries = try? fm.contentsOfDirectory(at: storagePaths.backupRoot, includingPropertiesForKeys: nil) {
            for backupURL in backupEntries {
                let targetURL = storagePaths.extensionsRoot.appending(path: backupURL.lastPathComponent, directoryHint: .isDirectory)
                if !fm.fileExists(atPath: targetURL.path) {
                    try? fm.moveItem(at: backupURL, to: targetURL)
                } else {
                    try? fm.removeItem(at: backupURL)
                }
            }
        }
    }

    @discardableResult
    public func installOrUpdate(
        _ item: CatalogExtensionItem,
        allowInsecureHTTPByUser: Bool = false
    ) async throws -> InstalledExtension {
        let manifest = item.manifest
        guard item.isCompatible else {
            throw ExtensionError.incompatibleExtension(item.incompatibilityReason ?? "Incompatible with this Shiori version.")
        }
        guard let expectedSHA = manifest.sha256?.lowercased(), expectedSHA.count == 64 else {
            throw ExtensionError.missingArtifactField(extensionID: manifest.id, field: "sha256")
        }

        try ExtensionAPIVersionValidator.validate(manifest: manifest, hostAPIVersion: hostAPIVersion)
        if let minApp = SemanticVersion.parse(manifest.minAppVersion), minApp > hostAppVersion {
            throw ExtensionError.incompatibleExtension("Requires Shiori \(manifest.minAppVersion)+.")
        }

        try storagePaths.prepareDirectories()
        let fm = FileManager.default

        // 1. Download and validate bundle bytes.
        let bundleData = try await downloadBytes(from: item.resolvedBundleURL, maxBytes: maxBundleBytes)
        let actualSHA = Self.sha256Hex(bundleData)
        guard actualSHA == expectedSHA else {
            throw ExtensionError.checksumMismatch(expected: expectedSHA, actual: actualSHA)
        }
        guard let bundleScript = String(data: bundleData, encoding: .utf8) else {
            throw ExtensionError.dryRunFailed("Extension bundle is not valid UTF-8.")
        }

        // 2. Download optional icon (non-fatal if icon fetch fails).
        var iconData: Data?
        if let iconURL = item.resolvedIconURL {
            iconData = try? await downloadBytes(from: iconURL, maxBytes: 256 * 1024)
        }

        // 3. Stage files into .staging/<uuid>/.
        let stagingDir = storagePaths.stagingDirectory()
        var didMoveStaging = false
        defer {
            if !didMoveStaging {
                try? fm.removeItem(at: stagingDir)
            }
        }

        try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        let stagedManifestData = try JSONEncoder().encode(manifest)
        try stagedManifestData.write(to: stagingDir.appending(path: "manifest.json"), options: .atomic)
        try bundleData.write(to: stagingDir.appending(path: "index.js"), options: .atomic)
        if let iconData, !iconData.isEmpty {
            try iconData.write(to: stagingDir.appending(path: "icon.png"), options: .atomic)
        }

        // 4. Dry-run load in JSRuntimeManager under an isolated temp ID so existing extensions stay untouched.
        let dryRunID = "__dryrun__.\(UUID().uuidString.lowercased())"
        let dryRunManifest = ExtensionManifestDTO(
            id: dryRunID,
            name: manifest.name,
            versionName: manifest.versionName,
            versionCode: manifest.versionCode,
            apiVersion: manifest.apiVersion,
            minAppVersion: manifest.minAppVersion,
            lang: manifest.lang,
            nsfw: manifest.nsfw,
            supportsLatest: manifest.supportsLatest,
            allowInsecureHTTP: manifest.allowInsecureHTTP,
            baseURL: manifest.baseURL,
            entry: manifest.entry,
            iconURL: manifest.iconURL,
            sha256: manifest.sha256,
            authors: manifest.authors,
            changelog: manifest.changelog,
            issueURL: manifest.issueURL,
            deprecated: manifest.deprecated,
            deprecationMessage: manifest.deprecationMessage
        )
        do {
            try await runtimeManager.load(
                manifest: dryRunManifest,
                script: bundleScript,
                allowInsecureHTTPByUser: allowInsecureHTTPByUser
            )
            await runtimeManager.unload(extensionID: dryRunID)
        } catch {
            await runtimeManager.unload(extensionID: dryRunID)
            throw ExtensionError.dryRunFailed(error.localizedDescription)
        }

        // 5. Atomic directory swap with backup & rollback.
        let existing = try await installedRepository.fetchInstalledExtension(id: manifest.id)
        let targetDir = storagePaths.extensionDirectory(for: manifest.id)
        let backupDir = storagePaths.backupDirectory(for: manifest.id)
        var movedToBackup = false

        try? fm.removeItem(at: backupDir)
        if fm.fileExists(atPath: targetDir.path) {
            try fm.moveItem(at: targetDir, to: backupDir)
            movedToBackup = true
        }

        do {
            try fm.moveItem(at: stagingDir, to: targetDir)
            didMoveStaging = true

            let now = Date()
            let installed = InstalledExtension(
                id: manifest.id,
                repoID: item.repoID,
                name: manifest.name,
                versionName: manifest.versionName,
                versionCode: manifest.versionCode,
                apiVersion: manifest.apiVersion,
                lang: manifest.lang,
                baseURL: manifest.baseURL,
                isNSFW: manifest.nsfw,
                supportsLatest: manifest.supportsLatest,
                allowInsecureHTTP: manifest.allowInsecureHTTP,
                sha256: actualSHA,
                bundleRelativePath: storagePaths.relativeBundlePath(for: manifest.id),
                iconRelativePath: (iconData != nil && !(iconData?.isEmpty ?? true))
                    ? storagePaths.relativeIconPath(for: manifest.id)
                    : nil,
                isEnabled: existing?.isEnabled ?? true,
                issueURL: manifest.issueURL ?? item.repoIssueURL,
                changelog: manifest.changelog,
                authors: manifest.authors,
                installedAt: existing?.installedAt ?? now,
                updatedAt: now
            )

            try await installedRepository.upsertInstalledExtension(installed, syncSource: true)

            if installed.isEnabled {
                try await runtimeManager.reload(
                    manifest: manifest,
                    script: bundleScript,
                    allowInsecureHTTPByUser: allowInsecureHTTPByUser
                )
            } else {
                await runtimeManager.unload(extensionID: manifest.id)
            }

            if movedToBackup {
                try? fm.removeItem(at: backupDir)
            }

            try? await installedRepository.appendLog(
                PersistedExtensionLog(
                    extensionID: manifest.id,
                    level: "info",
                    message: existing == nil
                        ? "Installed \(manifest.name) v\(manifest.versionName)."
                        : "Updated \(manifest.name) to v\(manifest.versionName)."
                ),
                maxRowsPerExtension: 200
            )
            return installed
        } catch {
            // Rollback directory to previous working version.
            try? fm.removeItem(at: targetDir)
            if movedToBackup {
                try? fm.moveItem(at: backupDir, to: targetDir)
            }
            if let existing, existing.isEnabled,
               let oldScript = try? String(contentsOf: storagePaths.bundleURL(for: existing), encoding: .utf8),
               let oldManifest = try? readManifest(from: storagePaths.extensionDirectory(for: existing.id)) {
                try? await runtimeManager.reload(manifest: oldManifest, script: oldScript)
            }
            throw ExtensionError.installFailed(error.localizedDescription)
        }
    }

    public func setEnabled(
        extensionID: String,
        isEnabled: Bool,
        allowInsecureHTTPByUser: Bool = false
    ) async throws {
        try await installedRepository.setEnabled(extensionID: extensionID, isEnabled: isEnabled)
        if !isEnabled {
            await runtimeManager.unload(extensionID: extensionID)
            return
        }

        if let installed = try await installedRepository.fetchInstalledExtension(id: extensionID) {
            let bundleURL = storagePaths.bundleURL(for: installed)
            if FileManager.default.fileExists(atPath: bundleURL.path) {
                let script = try String(contentsOf: bundleURL, encoding: .utf8)
                let manifest = try readManifest(from: storagePaths.extensionDirectory(for: extensionID))
                try await runtimeManager.load(
                    manifest: manifest,
                    script: script,
                    allowInsecureHTTPByUser: allowInsecureHTTPByUser
                )
            }
        }
    }

    public func uninstall(extensionID: String) async throws {
        await runtimeManager.unload(extensionID: extensionID)
        let dir = storagePaths.extensionDirectory(for: extensionID)
        try? FileManager.default.removeItem(at: dir)
        try await installedRepository.deleteInstalledExtension(id: extensionID)
    }

    public func clearSourceData(extensionID: String) async throws {
        await runtimeManager.unload(extensionID: extensionID)
        cookieStore?.clearCookies(for: extensionID)
        let kvFile = storagePaths.kvStorageFileURL(for: extensionID)
        try? FileManager.default.removeItem(at: kvFile)
        try await installedRepository.clearLogs(extensionID: extensionID)

        if let installed = try await installedRepository.fetchInstalledExtension(id: extensionID),
           installed.isEnabled {
            let bundleURL = storagePaths.bundleURL(for: installed)
            if FileManager.default.fileExists(atPath: bundleURL.path),
               let script = try? String(contentsOf: bundleURL, encoding: .utf8),
               let manifest = try? readManifest(from: storagePaths.extensionDirectory(for: extensionID)) {
                try? await runtimeManager.load(manifest: manifest, script: script)
            }
        }
    }

    public func ensureLoaded(
        extensionID: String,
        allowInsecureHTTPByUser: Bool = false
    ) async throws -> JSExtensionClient {
        if await runtimeManager.state(for: extensionID) != .ready {
            guard let installed = try await installedRepository.fetchInstalledExtension(id: extensionID) else {
                throw ExtensionError.notFound("Extension '\(extensionID)' is not installed.")
            }
            guard installed.isEnabled else {
                throw ExtensionError.installFailed("Extension '\(extensionID)' is disabled.")
            }
            let bundleURL = storagePaths.bundleURL(for: installed)
            let script = try String(contentsOf: bundleURL, encoding: .utf8)
            let manifest = try readManifest(from: storagePaths.extensionDirectory(for: extensionID))
            try await runtimeManager.load(
                manifest: manifest,
                script: script,
                allowInsecureHTTPByUser: allowInsecureHTTPByUser
            )
        }
        return await runtimeManager.makeClient(for: extensionID)
    }

    // MARK: - Helpers

    private func downloadBytes(from url: URL, maxBytes: Int) async throws -> Data {
        do {
            try urlValidator.validate(url)
        } catch {
            throw ExtensionError.networkFailure(error.localizedDescription)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 30.0
        request.cachePolicy = .reloadIgnoringLocalCacheData

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await urlSession.data(for: request)
        } catch {
            throw ExtensionError.networkFailure(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw ExtensionError.networkFailure("HTTP \(status) while downloading '\(url.lastPathComponent)'.")
        }

        guard data.count <= maxBytes else {
            throw ExtensionError.bundleTooLarge(actualBytes: data.count, maxBytes: maxBytes)
        }
        return data
    }

    private func readManifest(from directory: URL) throws -> ExtensionManifestDTO {
        let manifestURL = directory.appending(path: "manifest.json")
        let data = try Data(contentsOf: manifestURL)
        return try JSONDecoder().decode(ExtensionManifestDTO.self, from: data)
    }

    public static func sha256Hex(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
