import Foundation

/// Client contract implemented by AniList, MyAnimeList, and test tracker providers.
public protocol TrackerClient: Sendable {
    var serviceID: TrackerServiceID { get }
    func fetchCurrentUser() async throws -> TrackerAccount
    func search(query: String) async throws -> [TrackerSearchResult]
    func fetchEntry(remoteMediaID: String) async throws -> TrackerRemoteEntry?
    func updateEntry(_ update: TrackerEntryUpdate) async throws -> TrackerRemoteEntry
    func refreshTokenIfNeeded() async throws
}
