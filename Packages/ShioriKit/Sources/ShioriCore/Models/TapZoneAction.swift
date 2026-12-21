import Foundation

/// Action produced by mapping a normalized tap coordinate against a `TapZoneLayout`.
public enum TapZoneAction: String, Sendable, Codable, Hashable {
    case previous
    case next
    case toggleHUD
    case none
}
