import Foundation
import ShioriCore

/// Result of pulling remote progress for a bound tracker entry.
public enum TrackerPullOutcome: Sendable, Equatable {
    case upToDate
    case applied(TrackerBinding)
    case conflict(localChapter: Double, remote: TrackerRemoteEntry)
}

/// Coordinates account connections, tracker bindings, conflict policies, and offline retry queue flushing.
public actor TrackerSyncCoordinator {
    public let trackerRepository: any TrackerRepository
    public let tokenStore: any TrackerTokenStore
    private let clients: [TrackerServiceID: any TrackerClient]
    private let conflictPolicyProvider: @Sendable () -> TrackerConflictPolicy
    private let backoffSchedule: [TimeInterval] = [30, 120, 600, 3600]

    public init(
        trackerRepository: any TrackerRepository,
        tokenStore: any TrackerTokenStore,
        clients: [TrackerServiceID: any TrackerClient],
        conflictPolicyProvider: @escaping @Sendable () -> TrackerConflictPolicy = { .keepHigher }
    ) {
        self.trackerRepository = trackerRepository
        self.tokenStore = tokenStore
        self.clients = clients
        self.conflictPolicyProvider = conflictPolicyProvider
    }

    public func client(for serviceID: TrackerServiceID) throws -> any TrackerClient {
        guard let client = clients[serviceID] else {
            throw TrackerError.clientNotConfigured(serviceID)
        }
        return client
    }

    public func connectAccount(serviceID: TrackerServiceID, token: OAuthToken) async throws -> TrackerAccount {
        let trackerClient = try client(for: serviceID)
        try tokenStore.saveToken(token, for: serviceID)
        do {
            let account = try await trackerClient.fetchCurrentUser()
            try await trackerRepository.upsertAccount(account)
            return account
        } catch {
            try? tokenStore.deleteToken(for: serviceID)
            throw error
        }
    }

    public func disconnectAccount(serviceID: TrackerServiceID) async throws {
        try tokenStore.deleteToken(for: serviceID)
        try await trackerRepository.deleteAccount(serviceID: serviceID)
    }

    public func search(serviceID: TrackerServiceID, query: String) async throws -> [TrackerSearchResult] {
        let trackerClient = try client(for: serviceID)
        return try await trackerClient.search(query: query)
    }

    public func bind(mangaID: Int64, result: TrackerSearchResult) async throws -> TrackerBinding {
        let existingRemote = try? await client(for: result.serviceID).fetchEntry(remoteMediaID: result.remoteMediaID)
        let binding = TrackerBinding(
            mangaID: mangaID,
            serviceID: result.serviceID,
            remoteMediaID: result.remoteMediaID,
            remoteTitle: result.title,
            remoteURL: result.remoteURL,
            status: existingRemote?.status ?? .reading,
            lastChapterRead: existingRemote?.lastChapterRead ?? 0,
            totalChapters: existingRemote?.totalChapters ?? result.totalChapters,
            score: existingRemote?.score ?? 0,
            lastSyncedAt: existingRemote != nil ? Date() : nil,
            syncState: .synced
        )
        return try await trackerRepository.upsertBinding(binding)
    }

    public func unbind(bindingID: Int64) async throws {
        try await trackerRepository.deleteBinding(id: bindingID)
    }

    @discardableResult
    public func updateAndPush(binding: TrackerBinding) async throws -> TrackerBinding {
        var working = binding
        working.syncState = .pendingPush
        working.lastError = nil
        working = try await trackerRepository.upsertBinding(working)

        let update = TrackerEntryUpdate(
            remoteMediaID: working.remoteMediaID,
            status: working.status,
            lastChapterRead: working.lastChapterRead,
            score: working.score,
            startedAt: working.startedAt,
            finishedAt: working.finishedAt
        )

        do {
            let trackerClient = try client(for: working.serviceID)
            let remote = try await trackerClient.updateEntry(update)
            working.status = remote.status
            working.lastChapterRead = remote.lastChapterRead
            working.score = remote.score
            working.lastSyncedAt = Date()
            working.syncState = .synced
            working.lastError = nil
            return try await trackerRepository.upsertBinding(working)
        } catch {
            // Queue offline / transient failure for retry.
            working.syncState = .pendingPush
            working.lastError = error.localizedDescription
            let saved = try await trackerRepository.upsertBinding(working)
            if let bindingID = saved.id,
               let data = try? JSONEncoder().encode(update),
               let json = String(data: data, encoding: .utf8) {
                _ = try await trackerRepository.enqueuePendingSync(
                    PendingTrackerSync(
                        bindingID: bindingID,
                        payloadJSON: json,
                        retryCount: 0,
                        nextAttemptAt: Date().addingTimeInterval(backoffSchedule[0])
                    )
                )
            }
            return saved
        }
    }

    /// Automatically pushes forward progress when a chapter finishes in the Reader or is marked read.
    public func onChapterCompleted(mangaID: Int64, chapterNumber: Double) async {
        guard chapterNumber > 0 else { return }
        guard let bindings = try? await trackerRepository.fetchBindings(mangaID: mangaID) else {
            return
        }

        for var binding in bindings where chapterNumber > binding.lastChapterRead {
            binding.lastChapterRead = chapterNumber
            if binding.status == .planToRead {
                binding.status = .reading
            }
            _ = try? await updateAndPush(binding: binding)
        }
    }

    /// Flushes due items in `pending_tracker_sync` with exponential backoff.
    @discardableResult
    public func flushPendingQueue(now: Date = Date()) async -> Int {
        guard let due = try? await trackerRepository.fetchDuePendingSyncs(now: now) else {
            return 0
        }

        var syncedCount = 0
        for item in due {
            guard let itemID = item.id,
                  var binding = try? await trackerRepository.fetchBinding(id: item.bindingID),
                  let data = item.payloadJSON.data(using: .utf8),
                  let update = try? JSONDecoder().decode(TrackerEntryUpdate.self, from: data) else {
                if let itemID = item.id {
                    try? await trackerRepository.deletePendingSync(id: itemID)
                }
                continue
            }

            do {
                let trackerClient = try client(for: binding.serviceID)
                let remote = try await trackerClient.updateEntry(update)
                binding.status = remote.status
                binding.lastChapterRead = max(binding.lastChapterRead, remote.lastChapterRead)
                binding.score = remote.score
                binding.lastSyncedAt = now
                binding.syncState = .synced
                binding.lastError = nil
                _ = try await trackerRepository.upsertBinding(binding)
                try await trackerRepository.deletePendingSync(id: itemID)
                syncedCount += 1
            } catch {
                let nextRetry = item.retryCount + 1
                let delay = backoffSchedule[min(nextRetry, backoffSchedule.count - 1)]
                try? await trackerRepository.markPendingSyncFailed(
                    id: itemID,
                    retryCount: nextRetry,
                    nextAttemptAt: now.addingTimeInterval(delay)
                )
                binding.syncState = .error
                binding.lastError = error.localizedDescription
                _ = try? await trackerRepository.upsertBinding(binding)
            }
        }
        return syncedCount
    }

    public func pullRemote(binding: TrackerBinding) async throws -> TrackerPullOutcome {
        let trackerClient = try client(for: binding.serviceID)
        guard let remote = try await trackerClient.fetchEntry(remoteMediaID: binding.remoteMediaID) else {
            return .upToDate
        }
        guard remote.lastChapterRead != binding.lastChapterRead || remote.status != binding.status else {
            return .upToDate
        }

        let policy = conflictPolicyProvider()
        switch policy {
        case .keepHigher:
            if remote.lastChapterRead > binding.lastChapterRead {
                var updated = binding
                updated.lastChapterRead = remote.lastChapterRead
                updated.status = remote.status
                updated.score = remote.score
                updated.lastSyncedAt = Date()
                updated.syncState = .synced
                return .applied(try await trackerRepository.upsertBinding(updated))
            } else {
                return .applied(try await updateAndPush(binding: binding))
            }
        case .localWins:
            return .applied(try await updateAndPush(binding: binding))
        case .alwaysAsk:
            return .conflict(localChapter: binding.lastChapterRead, remote: remote)
        }
    }
}
