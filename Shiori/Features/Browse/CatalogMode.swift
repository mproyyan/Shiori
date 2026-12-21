import Foundation

/// Feed mode displayed in `SourceCatalogView`.
enum CatalogMode: String, CaseIterable, Identifiable, Sendable {
    case popular
    case latest
    case search

    var id: String { rawValue }

    var title: String {
        switch self {
        case .popular: String(localized: "Popular")
        case .latest: String(localized: "Latest")
        case .search: String(localized: "Search")
        }
    }
}
