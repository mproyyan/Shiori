import Foundation

/// Presentation payload for launching the full-screen reader cover.
struct ReaderPresentationItem: Identifiable, Hashable, Sendable {
    var id: Int64 { chapterID }
    let mangaID: Int64
    let chapterID: Int64
    let initialPage: Int?

    init(mangaID: Int64, chapterID: Int64, initialPage: Int? = nil) {
        self.mangaID = mangaID
        self.chapterID = chapterID
        self.initialPage = initialPage
    }
}
