import Foundation

/// Configurable tap-zone geometry for single-tap navigation and HUD toggling.
public enum TapZoneLayout: Int, Sendable, Codable, Hashable, CaseIterable {
    case defaultThreeZone = 0
    case lShaped = 1
    case kindlish = 2
    case edge = 3
    case disabled = 4
}
