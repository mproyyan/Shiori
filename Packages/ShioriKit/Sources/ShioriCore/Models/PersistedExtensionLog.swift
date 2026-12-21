import Foundation

/// Persisted diagnostic log entry recorded for an installed extension.
public struct PersistedExtensionLog: Identifiable, Sendable, Equatable, Hashable, Codable {
    public var id: Int64?
    public let extensionID: String
    public let level: String
    public let message: String
    public let stackTrace: String?
    public let createdAt: Date

    public init(
        id: Int64? = nil,
        extensionID: String,
        level: String,
        message: String,
        stackTrace: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.extensionID = extensionID
        self.level = level
        self.message = message
        self.stackTrace = stackTrace
        self.createdAt = createdAt
    }
}
