import Foundation
import Observation
import ShioriCore
import ShioriSync

/// ViewModel managing `.shioribk` backup creation, JSON export, `.tachibk` / `.shioribk` restore preview, and retention settings.
@MainActor
@Observable
final class BackupRestoreViewModel {
    var options = BackupSectionOptions.all
    var syncSettings: SyncSettings
    var restoreMode: BackupRestoreMode = .merge
    private(set) var isWorking = false
    private(set) var exportedFileURL: URL?
    private(set) var pendingImportData: Data?
    private(set) var previewSummary: BackupPreviewSummary?
    private(set) var lastReport: BackupImportReport?
    var errorMessage: String?
    var statusMessage: String?

    private let backupService: BackupService
    private let settingsStore: any AppSettingsStore

    init(
        backupService: BackupService,
        settingsStore: any AppSettingsStore
    ) {
        self.backupService = backupService
        self.settingsStore = settingsStore
        self.syncSettings = settingsStore.loadSettings().syncSettings
    }

    func createShioriBackup() async {
        isWorking = true
        defer { isWorking = false }

        do {
            let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
            let data = try await backupService.exportShioriBackup(options: options, appVersion: appVersion)
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd_HH-mm"
            let url = FileManager.default.temporaryDirectory
                .appending(path: "shiori_\(formatter.string(from: Date())).shioribk")
            try data.write(to: url, options: .atomic)
            exportedFileURL = url
            statusMessage = String(localized: "Backup created (\(ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file))).")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func exportPortableJSON() async {
        isWorking = true
        defer { isWorking = false }

        do {
            let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
            let data = try await backupService.exportPortableJSON(appVersion: appVersion)
            let url = FileManager.default.temporaryDirectory.appending(path: "shiori-library-v1.json")
            try data.write(to: url, options: .atomic)
            exportedFileURL = url
            statusMessage = String(localized: "Exported portable JSON (\(ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file))).")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func loadImportFile(data: Data) async {
        isWorking = true
        defer { isWorking = false }

        do {
            let summary = try await backupService.previewBackup(data: data)
            pendingImportData = data
            previewSummary = summary
            errorMessage = nil
        } catch {
            pendingImportData = nil
            previewSummary = nil
            errorMessage = error.localizedDescription
        }
    }

    func confirmRestore() async {
        guard let data = pendingImportData else { return }
        isWorking = true
        defer { isWorking = false }

        do {
            let report = try await backupService.restoreBackup(data: data, mode: restoreMode)
            lastReport = report
            pendingImportData = nil
            previewSummary = nil
            statusMessage = String(localized: "Imported \(report.importedManga) manga and \(report.importedChapters) chapters.")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func cancelRestorePreview() {
        pendingImportData = nil
        previewSummary = nil
    }

    func saveAutoBackupSettings() {
        var settings = settingsStore.loadSettings()
        settings.syncSettings.autoBackupFrequency = syncSettings.autoBackupFrequency
        settings.syncSettings.autoBackupRetentionCount = max(1, syncSettings.autoBackupRetentionCount)
        settingsStore.saveSettings(settings)
    }

    func runAutoBackupNow() async {
        isWorking = true
        defer { isWorking = false }
        do {
            let url = try await backupService.runScheduledBackup(retentionCount: syncSettings.autoBackupRetentionCount)
            statusMessage = String(localized: "Saved \(url.lastPathComponent).")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func dismissError() { errorMessage = nil }
}
