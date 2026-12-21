import Foundation

/// Segments displayed in the top-level Browse tab.
enum BrowseSegment: String, CaseIterable, Identifiable, Sendable {
    case sources
    case extensions

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sources: String(localized: "Sources")
        case .extensions: String(localized: "Extensions")
        }
    }
}
