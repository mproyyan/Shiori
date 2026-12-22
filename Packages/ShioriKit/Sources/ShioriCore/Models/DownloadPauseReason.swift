import Foundation

/// Reason why the download queue is globally paused.
public enum DownloadPauseReason: String, Sendable, Codable, Hashable, Equatable {
    case userPaused
    case cellularRestricted
    case insufficientStorage
    case offline

    public var displayMessage: String {
        switch self {
        case .userPaused:
            "Downloads are paused."
        case .cellularRestricted:
            "Paused on cellular data. Connect to Wi-Fi or disable Wi-Fi Only to resume."
        case .insufficientStorage:
            "Paused because available storage dropped below the safety reserve."
        case .offline:
            "Waiting for an internet connection."
        }
    }
}
