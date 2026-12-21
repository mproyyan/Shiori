import Foundation

/// Repository contract for installed extensions and persisted extension logs.
public protocol InstalledExtensionRepository: Sendable {
    func observeInstalledExtensions() -> AsyncThrowingStream<[InstalledExtension], Error>
    func fetchInstalledExtensions() async throws -> [InstalledExtension]
    func fetchInstalledExtension(id: String) async throws -> InstalledExtension?
    func upsertInstalledExtension(_ ext: InstalledExtension, syncSource: Bool) async throws
    func setEnabled(extensionID: String, isEnabled: Bool) async throws
    func deleteInstalledExtension(id: String) async throws
    func countLibraryManga(forSourceID sourceID: String) async throws -> Int
    func appendLog(_ log: PersistedExtensionLog, maxRowsPerExtension: Int) async throws
    func fetchLogs(extensionID: String, limit: Int) async throws -> [PersistedExtensionLog]
    func clearLogs(extensionID: String) async throws
}
