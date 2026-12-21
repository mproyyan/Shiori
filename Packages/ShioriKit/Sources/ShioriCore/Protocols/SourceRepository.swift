import Foundation

/// Repository contract for installed, local, and built-in manga sources.
public protocol SourceRepository: Sendable {
    func observeSources(includeDisabled: Bool) -> AsyncThrowingStream<[MangaSource], Error>
    func fetchSource(id: String) async throws -> MangaSource?
    func upsertSource(_ source: MangaSource) async throws
    func setEnabled(sourceID: String, isEnabled: Bool) async throws
    func setPinned(sourceID: String, isPinned: Bool) async throws
}
