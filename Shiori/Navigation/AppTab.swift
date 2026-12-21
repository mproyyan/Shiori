import Foundation

/// Top-level tabs mirroring the Mihon-inspired navigation shell.
enum AppTab: String, CaseIterable, Hashable, Identifiable, Sendable {
    case library
    case updates
    case history
    case browse
    case more

    var id: Self { self }

    var title: String {
        switch self {
        case .library: String(localized: "Library")
        case .updates: String(localized: "Updates")
        case .history: String(localized: "History")
        case .browse: String(localized: "Browse")
        case .more: String(localized: "More")
        }
    }

    var systemImage: String {
        switch self {
        case .library: "books.vertical"
        case .updates: "clock.arrow.trianglehead.counterclockwise.rotate.90"
        case .history: "clock"
        case .browse: "safari"
        case .more: "ellipsis.circle"
        }
    }

    var accessibilityIdentifier: String {
        "tab.\(rawValue)"
    }
}
