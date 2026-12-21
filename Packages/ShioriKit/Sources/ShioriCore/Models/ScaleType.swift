import Foundation

/// Page scaling behavior applied inside paginated and continuous reader modes.
public enum ScaleType: Int, Sendable, Codable, Hashable, CaseIterable {
    case fitScreen = 0
    case fitWidth = 1
    case fitHeight = 2
    case original = 3
    case smartFit = 4
}
