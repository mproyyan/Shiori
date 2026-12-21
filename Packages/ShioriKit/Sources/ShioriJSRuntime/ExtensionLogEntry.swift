import Foundation

/// Structured log entry recorded for a single extension source.
public struct ExtensionLogEntry: Sendable, Equatable, Identifiable, Codable {
    public let id: UUID
    public let timestamp: Date
    public let sourceID: String
    public let level: ExtensionLogLevel
    public let message: String

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        sourceID: String,
        level: ExtensionLogLevel,
        message: String
    ) {
        self.id = id
        self.timestamp = timestamp
        self.sourceID = sourceID
        self.level = level
        self.message = message
    }
}
