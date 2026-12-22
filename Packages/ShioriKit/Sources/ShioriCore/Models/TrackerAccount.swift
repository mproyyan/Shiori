import Foundation

/// Connected external tracker account metadata. OAuth tokens live exclusively in Keychain.
public struct TrackerAccount: Identifiable, Sendable, Equatable, Hashable, Codable {
    public var id: TrackerServiceID { serviceID }
    public let serviceID: TrackerServiceID
    public var username: String
    public var avatarURL: String?
    public var userRemoteID: String?
    public var connectedAt: Date
    public var lastSyncAt: Date?

    public init(
        serviceID: TrackerServiceID,
        username: String,
        avatarURL: String? = nil,
        userRemoteID: String? = nil,
        connectedAt: Date = Date(),
        lastSyncAt: Date? = nil
    ) {
        self.serviceID = serviceID
        self.username = username
        self.avatarURL = avatarURL
        self.userRemoteID = userRemoteID
        self.connectedAt = connectedAt
        self.lastSyncAt = lastSyncAt
    }
}
