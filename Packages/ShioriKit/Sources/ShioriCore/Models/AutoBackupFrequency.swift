import Foundation

/// Frequency schedule for automatic local `.shioribk` backups.
public enum AutoBackupFrequency: String, CaseIterable, Identifiable, Sendable, Hashable, Codable {
    case off
    case daily
    case weekly

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .off: "Off"
        case .daily: "Daily"
        case .weekly: "Weekly"
        }
    }
}
