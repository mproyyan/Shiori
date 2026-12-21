import Foundation
import ShioriCore

/// Independent per-source streaming state displayed in `GlobalSearchView`.
enum GlobalSearchRowState: Sendable {
    case loading
    case results([RemoteMangaDTO])
    case empty
    case failed(SourceError)
}
