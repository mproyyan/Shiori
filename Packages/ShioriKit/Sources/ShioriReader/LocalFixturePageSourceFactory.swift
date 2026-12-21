import Foundation
import ShioriCore

/// Default Milestone 2 `PageSourceFactory` returning procedural local fixture pages.
public struct LocalFixturePageSourceFactory: PageSourceFactory, Sendable {
    private let outputDirectory: URL?

    public init(outputDirectory: URL? = nil) {
        self.outputDirectory = outputDirectory
    }

    public func makePageSource(for manga: Manga, chapter: Chapter) async throws -> any PageSource {
        LocalFixturePageSource(manga: manga, chapter: chapter, outputDirectory: outputDirectory)
    }
}
