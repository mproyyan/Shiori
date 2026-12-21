import Foundation

/// Three-state filter selection matching the JS Extension API v1.0 contract.
public enum TriStateValue: String, Sendable, Codable, Hashable, CaseIterable {
    case ignore
    case include
    case exclude
}
