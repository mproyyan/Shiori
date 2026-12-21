import Foundation

/// Repository contract for managing user-added extension repositories.
public protocol ExtensionRepoRepository: Sendable {
    func observeRepos() -> AsyncThrowingStream<[ExtensionRepo], Error>
    func fetchRepos() async throws -> [ExtensionRepo]
    func fetchRepo(id: Int64) async throws -> ExtensionRepo?
    func fetchRepo(url: String) async throws -> ExtensionRepo?
    func upsertRepo(_ repo: ExtensionRepo) async throws -> ExtensionRepo
    func deleteRepo(id: Int64) async throws
}
