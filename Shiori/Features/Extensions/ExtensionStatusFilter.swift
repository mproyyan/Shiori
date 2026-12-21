import Foundation

/// Availability filter applied in the Extensions discovery list.
enum ExtensionStatusFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case installed
    case notInstalled

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: String(localized: "All")
        case .installed: String(localized: "Installed")
        case .notInstalled: String(localized: "Not Installed")
        }
    }
}
