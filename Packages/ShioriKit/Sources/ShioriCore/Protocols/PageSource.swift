import Foundation

/// Unified page-loading abstraction consumed by the native reader across local, downloaded, and remote chapters.
public protocol PageSource: Sendable {
    func loadPages() async throws -> [Page]
    func loadImageData(for page: Page) async throws -> Data
    func refreshPageList() async throws -> [Page]
}
