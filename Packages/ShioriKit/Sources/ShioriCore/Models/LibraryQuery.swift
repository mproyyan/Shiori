import Foundation

/// Query parameters for observing filtered and sorted library entries.
public struct LibraryQuery: Sendable, Equatable, Hashable, Codable {
    public var searchText: String
    public var categoryID: Int64?
    public var filters: Set<LibraryFilterOption>
    public var sortOption: LibrarySortOption
    public var sortDirection: SortDirection

    public init(
        searchText: String = "",
        categoryID: Int64? = nil,
        filters: Set<LibraryFilterOption> = [],
        sortOption: LibrarySortOption = .alphabetical,
        sortDirection: SortDirection = .ascending
    ) {
        self.searchText = searchText
        self.categoryID = categoryID
        self.filters = filters
        self.sortOption = sortOption
        self.sortDirection = sortDirection
    }
}
