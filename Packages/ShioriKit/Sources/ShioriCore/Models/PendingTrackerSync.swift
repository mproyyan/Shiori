import Foundation

/// Queued tracker mutation persisted for retry while offline or after transient failures.
public struct PendingTrackerSync: Identifiable, Sendable, Equatable, Hashable, Codable {
    public var id: Int64?
    public let bindingID: Int64
    public var payloadJSON: String
    public var retryCount: Int
    public var nextAttemptAt: Date
    public let createdAt: Date

    public init(
        id: Int64? = nil,
        bindingID: Int64,
        payloadJSON: String,
        retryCount: Int = 0,
        nextAttemptAt: Date = Date(),
        createdAt: Date = Date()
    ) {
        self.id = id
        self.bindingID = bindingID
        self.payloadJSON = payloadJSON
        self.retryCount = retryCount
        self.nextAttemptAt = nextAttemptAt
        self.createdAt = createdAt
    }
}
