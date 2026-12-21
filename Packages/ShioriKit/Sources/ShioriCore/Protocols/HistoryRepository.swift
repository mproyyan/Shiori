import Foundation

/// Repository contract for managing reading history records.
public protocol HistoryRepository: Sendable {
    func observeHistory(search: String?, limit: Int) -> AsyncThrowingStream<[HistoryEntry], Error>
    func recordRead(mangaID: Int64, chapterID: Int64, at date: Date) async throws
    func deleteEntry(id: Int64) async throws
    func clearAll() async throws
}
