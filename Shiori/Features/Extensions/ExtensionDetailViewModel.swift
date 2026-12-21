import Foundation
import Observation
import ShioriCore
import ShioriExtensions
import ShioriJSRuntime

/// ViewModel managing an installed extension's details, toggle, update, data reset, logs, and diagnostics.
@MainActor
@Observable
final class ExtensionDetailViewModel {
    let extensionID: String

    private(set) var installed: InstalledExtension?
    private(set) var availableUpdate: CatalogExtensionItem?
    private(set) var repoName: String?
    private(set) var libraryMangaCount = 0
    private(set) var runtimeLogs: [ExtensionLogEntry] = []
    private(set) var persistedLogs: [PersistedExtensionLog] = []
    private(set) var iconURL: URL?
    private(set) var isWorking = false
    private(set) var didUninstall = false

    var isShowingUninstallConfirmation = false
    var statusBanner: String?
    var errorMessage: String?

    private let installedRepository: any InstalledExtensionRepository
    private let repoRepository: any ExtensionRepoRepository
    private let repoService: ExtensionRepoService
    private let installer: ExtensionInstaller
    private let runtimeManager: JSRuntimeManager
    private let storagePaths: ExtensionStoragePaths

    init(
        extensionID: String,
        installedRepository: any InstalledExtensionRepository,
        repoRepository: any ExtensionRepoRepository,
        repoService: ExtensionRepoService,
        installer: ExtensionInstaller,
        runtimeManager: JSRuntimeManager,
        storagePaths: ExtensionStoragePaths
    ) {
        self.extensionID = extensionID
        self.installedRepository = installedRepository
        self.repoRepository = repoRepository
        self.repoService = repoService
        self.installer = installer
        self.runtimeManager = runtimeManager
        self.storagePaths = storagePaths
    }

    func load() async {
        do {
            installed = try await installedRepository.fetchInstalledExtension(id: extensionID)
            if let installed {
                iconURL = storagePaths.iconURL(for: installed)
                if let repoID = installed.repoID {
                    repoName = try await repoRepository.fetchRepo(id: repoID)?.name
                } else {
                    repoName = nil
                }
                let catalog = (try? await repoService.loadCachedCatalog()) ?? []
                availableUpdate = catalog.first {
                    $0.manifest.id == installed.id && $0.manifest.versionCode > installed.versionCode
                }
            }
            libraryMangaCount = try await installedRepository.countLibraryManga(forSourceID: extensionID)
            runtimeLogs = await runtimeManager.logs(for: extensionID)
            persistedLogs = try await installedRepository.fetchLogs(extensionID: extensionID, limit: 100)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func setEnabled(_ enabled: Bool) async {
        isWorking = true
        defer { isWorking = false }

        do {
            try await installer.setEnabled(extensionID: extensionID, isEnabled: enabled)
            installed?.isEnabled = enabled
            runtimeLogs = await runtimeManager.logs(for: extensionID)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func installUpdate() async {
        guard let update = availableUpdate else { return }
        isWorking = true
        defer { isWorking = false }

        do {
            _ = try await installer.installOrUpdate(update)
            await load()
            statusBanner = "Updated to v\(update.manifest.versionName)."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func clearSourceData() async {
        isWorking = true
        defer { isWorking = false }

        do {
            try await installer.clearSourceData(extensionID: extensionID)
            persistedLogs = []
            runtimeLogs = await runtimeManager.logs(for: extensionID)
            statusBanner = "Cleared cookies, storage, and logs."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func uninstall() async {
        isWorking = true
        defer { isWorking = false }

        do {
            try await installer.uninstall(extensionID: extensionID)
            didUninstall = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func buildDiagnosticReport(
        appVersion: String = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0",
        osVersion: String = ProcessInfo.processInfo.operatingSystemVersionString
    ) -> String {
        guard let installed else { return "" }
        let lastError = persistedLogs.first(where: { $0.level == "error" })?.message
        return DiagnosticReportBuilder.buildReport(
            appVersion: appVersion,
            osVersion: osVersion,
            extensionInfo: installed,
            repoName: repoName,
            lastError: lastError,
            runtimeLogs: runtimeLogs,
            persistedLogs: persistedLogs
        )
    }

    func dismissError() {
        errorMessage = nil
    }
}
