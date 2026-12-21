import Foundation
import ShioriCore

/// Streams chapter pages from a remote `SourceClient` with single-retry signed-URL expiry recovery.
public actor RemotePageSource: PageSource {
    private let client: any SourceClient
    private let chapterURL: String
    private let httpSession: SourceHTTPSession
    private let allowInsecureHTTP: Bool
    private var cachedPages: [RemotePageDTO] = []
    private var didRefreshForExpiry = false

    public init(
        client: any SourceClient,
        chapterURL: String,
        httpSession: SourceHTTPSession,
        allowInsecureHTTP: Bool = false
    ) {
        self.client = client
        self.chapterURL = chapterURL
        self.httpSession = httpSession
        self.allowInsecureHTTP = allowInsecureHTTP
    }

    public func loadPages() async throws -> [Page] {
        let dtos = try await client.getPageList(chapterURL: chapterURL)
        cachedPages = dtos
        return dtos.map { dto in
            Page(
                index: dto.index,
                imageURL: dto.imageURL,
                pageURL: dto.pageURL,
                headers: dto.headers ?? [:]
            )
        }
    }

    public func loadImageData(for page: Page) async throws -> Data {
        guard let dto = cachedPages.first(where: { $0.index == page.index }) else {
            throw SourceError.pageNotFound(page.index)
        }

        let imageRequest = try await client.getImageRequest(page: dto)
        do {
            return try await httpSession.fetchValidatedImage(
                request: imageRequest,
                sourceID: client.sourceID,
                allowInsecureHTTP: allowInsecureHTTP
            )
        } catch SourceError.httpStatus(let code, _) where (code == 403 || code == 410) && !didRefreshForExpiry {
            didRefreshForExpiry = true
            _ = try await refreshPageList()
            guard let refreshed = cachedPages.first(where: { $0.index == page.index }) else {
                throw SourceError.pageNotFound(page.index)
            }
            let retryRequest = try await client.getImageRequest(page: refreshed)
            return try await httpSession.fetchValidatedImage(
                request: retryRequest,
                sourceID: client.sourceID,
                allowInsecureHTTP: allowInsecureHTTP
            )
        }
    }

    public func refreshPageList() async throws -> [Page] {
        try await loadPages()
    }
}
