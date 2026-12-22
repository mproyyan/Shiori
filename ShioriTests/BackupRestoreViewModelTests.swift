import Foundation
import ShioriCore
import ShioriPersistence
import ShioriSync
import Testing
@testable import Shiori

@MainActor
@Suite("BackupRestoreViewModel")
struct BackupRestoreViewModelTests {
    @Test("Creates .shioribk backup, previews counts, and restores cleanly")
    func exportPreviewAndRestore() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "ShioriVMBk-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: dir) }

        let settingsStore = UserDefaultsSettingsStore(userDefaults: UserDefaults(suiteName: "ShioriBkVM-\(UUID().uuidString)")!)
        let srcDB = try DatabaseManager.makeInMemory()
        _ = try await GRDBMangaRepository(databaseManager: srcDB).upsertManga(
            Manga(sourceID: "fixture", url: "/b/1", title: "Backup Manga", isFavorite: true)
        )
        let srcService = BackupService(databaseManager: srcDB, settingsStore: settingsStore, backupsDirectory: dir)
        let vm = BackupRestoreViewModel(backupService: srcService, settingsStore: settingsStore)

        await vm.createShioriBackup()
        let exportedURL = try #require(vm.exportedFileURL)
        let archiveData = try Data(contentsOf: exportedURL)

        let dstDB = try DatabaseManager.makeInMemory()
        let dstService = BackupService(databaseManager: dstDB, settingsStore: settingsStore, backupsDirectory: dir)
        let dstVM = BackupRestoreViewModel(backupService: dstService, settingsStore: settingsStore)

        await dstVM.loadImportFile(data: archiveData)
        #expect(dstVM.previewSummary?.mangaCount == 1)
        #expect(dstVM.previewSummary?.format == .shioribk)

        dstVM.restoreMode = .merge
        await dstVM.confirmRestore()
        #expect(dstVM.lastReport?.importedManga == 1)
        #expect(dstVM.previewSummary == nil)
    }
}
