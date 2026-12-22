import Foundation

/// Repository contract for tracker accounts, bindings, offline sync queue, updates, and duplicate management.
public protocol TrackerRepository: Sendable {
    func observeAccounts() -> AsyncThrowingStream<[TrackerAccount], Error>
    func fetchAccounts() async throws -> [TrackerAccount]
    func fetchAccount(serviceID: TrackerServiceID) async throws -> TrackerAccount?
    func upsertAccount(_ account: TrackerAccount) async throws
    func deleteAccount(serviceID: TrackerServiceID) async throws

    func observeBindings(mangaID: Int64) -> AsyncThrowingStream<[TrackerBinding], Error>
    func fetchBindings(mangaID: Int64) async throws -> [TrackerBinding]
    func fetchAllBindings() async throws -> [TrackerBinding]
    func fetchBinding(id: Int64) async throws -> TrackerBinding?
    func upsertBinding(_ binding: TrackerBinding) async throws -> TrackerBinding
    func deleteBinding(id: Int64) async throws

    func enqueuePendingSync(_ sync: PendingTrackerSync) async throws -> PendingTrackerSync
    func fetchDuePendingSyncs(now: Date) async throws -> [PendingTrackerSync]
    func fetchPendingSyncCount() async throws -> Int
    func markPendingSyncFailed(id: Int64, retryCount: Int, nextAttemptAt: Date) async throws
    func deletePendingSync(id: Int64) async throws

    func fetchIgnoredDuplicatePairs() async throws -> Set<String>
    func ignoreDuplicatePair(mangaIDA: Int64, mangaIDB: Int64) async throws

    func observeRecentUpdates(limit: Int) -> AsyncThrowingStream<[UpdateEntry], Error>
    func fetchRecentUpdates(limit: Int) async throws -> [UpdateEntry]

    func mergeDuplicateManga(primaryID: Int64, secondaryID: Int64) async throws
}
