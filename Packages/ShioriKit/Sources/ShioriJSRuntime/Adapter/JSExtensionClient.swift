import Foundation
import ShioriCore

/// Adapts a loaded JavaScript extension inside `JSRuntimeManager` to `ShioriCore.SourceClient` (API v1.0).
public struct JSExtensionClient: SourceClient, Sendable {
    public let sourceID: String
    private let runtime: JSRuntimeManager
    private let timeoutSeconds: TimeInterval?

    public init(
        sourceID: String,
        runtime: JSRuntimeManager,
        timeoutSeconds: TimeInterval? = nil
    ) {
        self.sourceID = sourceID
        self.runtime = runtime
        self.timeoutSeconds = timeoutSeconds
    }

    public func getPopularManga(page: Int) async throws -> MangaPageDTO {
        let args = try encodeArguments([page])
        return try await invokeAndDecode(method: "getPopularManga", argumentsJSON: args)
    }

    public func getLatestUpdates(page: Int) async throws -> MangaPageDTO {
        let args = try encodeArguments([page])
        return try await invokeAndDecode(method: "getLatestUpdates", argumentsJSON: args)
    }

    public func searchManga(query: String, page: Int, filters: [FilterValue]) async throws -> MangaPageDTO {
        let filtersData = try JSONEncoder().encode(filters)
        let filtersJSON = String(data: filtersData, encoding: .utf8) ?? "[]"
        let args = try encodeRawArguments([
            encodeScalar(query),
            String(page),
            filtersJSON
        ])
        return try await invokeAndDecode(method: "searchManga", argumentsJSON: args)
    }

    public func getMangaDetails(mangaURL: String) async throws -> RemoteMangaDTO {
        let args = try encodeArguments([mangaURL])
        return try await invokeAndDecode(method: "getMangaDetails", argumentsJSON: args)
    }

    public func getChapterList(mangaURL: String) async throws -> [RemoteChapterDTO] {
        let args = try encodeArguments([mangaURL])
        return try await invokeAndDecode(method: "getChapterList", argumentsJSON: args)
    }

    public func getPageList(chapterURL: String) async throws -> [RemotePageDTO] {
        let args = try encodeArguments([chapterURL])
        return try await invokeAndDecode(method: "getPageList", argumentsJSON: args)
    }

    public func getImageRequest(page: RemotePageDTO) async throws -> ImageRequestDTO {
        let pageData = try JSONEncoder().encode(page)
        let pageJSON = String(data: pageData, encoding: .utf8) ?? "{}"
        let args = try encodeRawArguments([pageJSON])
        return try await invokeAndDecode(method: "getImageRequest", argumentsJSON: args)
    }

    public func getFilterList() async throws -> [FilterDefinition] {
        try await invokeAndDecode(method: "getFilterList", argumentsJSON: "[]")
    }

    private func invokeAndDecode<Result: Decodable>(
        method: String,
        argumentsJSON: String
    ) async throws -> Result {
        let data = try await runtime.invoke(
            extensionID: sourceID,
            method: method,
            argumentsJSON: argumentsJSON,
            timeoutSeconds: timeoutSeconds
        )
        do {
            return try JSONDecoder().decode(Result.self, from: data)
        } catch {
            throw RuntimeError.decodingFailed(
                method: method,
                detail: DecodingErrorFormatter.describe(error)
            )
        }
    }

    private func encodeArguments<T: Encodable>(_ arguments: [T]) throws -> String {
        let data = try JSONEncoder().encode(arguments)
        guard let string = String(data: data, encoding: .utf8) else {
            throw RuntimeError.invalidBridgeArguments("Failed to encode arguments as UTF-8 JSON.")
        }
        return string
    }

    private func encodeScalar<T: Encodable>(_ value: T) throws -> String {
        let data = try JSONEncoder().encode(value)
        guard let string = String(data: data, encoding: .utf8) else {
            throw RuntimeError.invalidBridgeArguments("Failed to encode argument scalar as UTF-8 JSON.")
        }
        return string
    }

    private func encodeRawArguments(_ jsonFragments: [String]) throws -> String {
        "[\(jsonFragments.joined(separator: ","))]"
    }
}
