import Foundation

/// Controls whether downloaded chapter files are removed after a chapter is marked read.
public enum AutoDeleteAfterReadPolicy: String, CaseIterable, Identifiable, Sendable, Codable, Hashable {
    case disabled
    case prompt
    case automatic

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .disabled: "Disabled"
        case .prompt: "Ask Before Deleting"
        case .automatic: "Delete Automatically"
        }
    }
}
