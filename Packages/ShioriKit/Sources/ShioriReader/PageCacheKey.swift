import Foundation

/// Stable cache identifier scoped to chapter, page index, and source content key.
public struct PageCacheKey: Sendable, Hashable, Equatable {
    public let chapterID: Int64
    public let pageIndex: Int
    public let contentID: String

    public init(chapterID: Int64, pageIndex: Int, contentID: String = "") {
        self.chapterID = chapterID
        self.pageIndex = pageIndex
        self.contentID = contentID
    }

    public var storageFilename: String {
        let raw = "\(chapterID)_\(pageIndex)_\(contentID)"
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in raw.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return "\(chapterID)-\(pageIndex)-\(String(hash, radix: 16))"
    }
}
