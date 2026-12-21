import Foundation
import ShioriCore

/// Pagination state shared across Popular, Latest, and Search catalog feeds.
enum PaginationState: Equatable, Sendable {
    case idle
    case loadingFirstPage
    case loadingNextPage
    case loaded(hasNextPage: Bool)
    case failed(SourceError, failedPage: Int)
}
