import Foundation

/// Explicit lifecycle states for a managed JavaScript extension instance.
public enum ExtensionLifecycleState: String, Sendable, Equatable, Hashable, Codable {
    case unloaded
    case validating
    case loading
    case ready
    case faulted
    case unloading
    case rejected
}
