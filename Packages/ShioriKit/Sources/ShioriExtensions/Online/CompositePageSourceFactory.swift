import Foundation
import ShioriCore
import ShioriReader

/// Dispatches local/fixture manga to `LocalFixturePageSourceFactory` and online extensions to `RemotePageSource`.
public struct CompositePageSourceFactory: PageSourceFactory, Sendable {
    private let localFactory: LocalFixturePageSourceFactory
    private let clientRegistry: SourceClientRegistry
    private let httpSession: SourceHTTPSession

    public init(
        localFactory: LocalFixturePageSourceFactory,
        clientRegistry: SourceClientRegistry,
        httpSession: SourceHTTPSession
    ) {
        self.localFactory = localFactory
        self.clientRegistry = clientRegistry
        self.httpSession = httpSession
    }

    public func makePageSource(for manga: Manga, chapter: Chapter) async throws -> any PageSource {
        if manga.sourceID == ShioriContract.localSourceID || manga.sourceID == "fixture" {
            return try await localFactory.makePageSource(for: manga, chapter: chapter)
        }

        let client = try await clientRegistry.client(for: manga.sourceID)
        return RemotePageSource(
            client: client,
            chapterURL: chapter.url,
            httpSession: httpSession
        )
    }
}
