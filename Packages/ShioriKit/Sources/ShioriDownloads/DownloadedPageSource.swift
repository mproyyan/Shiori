import Foundation
import ShioriCore

/// Serves verified chapter pages directly from disk with zero network dependency.
public actor DownloadedPageSource: PageSource {
    private let chapterDirectory: URL
    private let fileStore: DownloadFileStore
    private var manifest: DownloadedChapterManifest?

    public init(chapterDirectory: URL, fileStore: DownloadFileStore = .makeDefault()) {
        self.chapterDirectory = chapterDirectory
        self.fileStore = fileStore
    }

    public func loadPages() async throws -> [Page] {
        let loaded = try loadManifest()
        return loaded.pages
            .sorted { $0.index < $1.index }
            .map { entry in
                Page(index: entry.index, imageURL: entry.filename, pageURL: nil, headers: [:])
            }
    }

    public func loadImageData(for page: Page) async throws -> Data {
        let loaded = try loadManifest()
        guard let entry = loaded.pages.first(where: { $0.index == page.index }) else {
            throw DownloadError.missingPage(page.index)
        }
        let fileURL = chapterDirectory.appending(path: entry.filename)
        guard FileManager.default.fileExists(atPath: fileURL.path(percentEncoded: false)) else {
            throw DownloadError.missingPage(page.index)
        }
        return try Data(contentsOf: fileURL, options: .mappedIfSafe)
    }

    public func refreshPageList() async throws -> [Page] {
        manifest = nil
        return try await loadPages()
    }

    private func loadManifest() throws -> DownloadedChapterManifest {
        if let manifest { return manifest }
        let loaded = try fileStore.readManifest(in: chapterDirectory)
        manifest = loaded
        return loaded
    }
}
