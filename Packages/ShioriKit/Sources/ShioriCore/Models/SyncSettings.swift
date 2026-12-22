import Foundation

/// Non-secret user preferences controlling backups, tracking conflicts, and Smart Library Updates.
public struct SyncSettings: Sendable, Equatable, Codable {
    public var skipCompleted: Bool
    public var skipWithUnread: Bool
    public var skipNotStarted: Bool
    public var updateCategoryIDs: [Int64]
    public var updateWiFiOnly: Bool
    public var updateNotificationsEnabled: Bool
    public var autoBackupFrequency: AutoBackupFrequency
    public var autoBackupRetentionCount: Int
    public var trackerConflictPolicy: TrackerConflictPolicy
    public var anilistClientID: String
    public var malClientID: String

    public init(
        skipCompleted: Bool = true,
        skipWithUnread: Bool = false,
        skipNotStarted: Bool = false,
        updateCategoryIDs: [Int64] = [],
        updateWiFiOnly: Bool = true,
        updateNotificationsEnabled: Bool = false,
        autoBackupFrequency: AutoBackupFrequency = .off,
        autoBackupRetentionCount: Int = 5,
        trackerConflictPolicy: TrackerConflictPolicy = .keepHigher,
        anilistClientID: String = "",
        malClientID: String = ""
    ) {
        self.skipCompleted = skipCompleted
        self.skipWithUnread = skipWithUnread
        self.skipNotStarted = skipNotStarted
        self.updateCategoryIDs = updateCategoryIDs
        self.updateWiFiOnly = updateWiFiOnly
        self.updateNotificationsEnabled = updateNotificationsEnabled
        self.autoBackupFrequency = autoBackupFrequency
        self.autoBackupRetentionCount = max(1, autoBackupRetentionCount)
        self.trackerConflictPolicy = trackerConflictPolicy
        self.anilistClientID = anilistClientID
        self.malClientID = malClientID
    }
}
