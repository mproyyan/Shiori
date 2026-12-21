import Foundation
import ShioriCore
import ShioriExtensions
import ShioriJSRuntime
import ShioriPersistence

struct ExtMockResponse: Sendable {
    let statusCode: Int
    let headers: [String: String]
    let body: Data

    init(statusCode: Int = 200, headers: [String: String] = [:], body: Data = Data()) {
        self.statusCode = statusCode
        self.headers = headers
        self.body = body
    }

    init(statusCode: Int = 200, headers: [String: String] = ["Content-Type": "application/json"], string: String) {
        self.statusCode = statusCode
        self.headers = headers
        self.body = Data(string.utf8)
    }
}

final class ExtensionMockURLProtocol: URLProtocol, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) -> ExtMockResponse

    private static let lock = NSLock()
    private nonisolated(unsafe) static var handlersByHost: [String: Handler] = [:]

    static func register(host: String, handler: @escaping Handler) {
        lock.lock()
        handlersByHost[host.lowercased()] = handler
        lock.unlock()
    }

    static func unregister(host: String) {
        lock.lock()
        handlersByHost.removeValue(forKey: host.lowercased())
        lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool {
        guard let host = request.url?.host?.lowercased() else { return false }
        lock.lock()
        let exists = handlersByHost[host] != nil
        lock.unlock()
        return exists
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, let host = url.host?.lowercased() else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }

        Self.lock.lock()
        let handler = Self.handlersByHost[host]
        Self.lock.unlock()

        guard let handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }

        let stub = handler(request)
        guard let response = HTTPURLResponse(
            url: url,
            statusCode: stub.statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: stub.headers
        ) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }

        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if !stub.body.isEmpty {
            client?.urlProtocol(self, didLoad: stub.body)
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

enum ExtTestHarness {
    static func uniqueHost(prefix: String = "repo") -> String {
        "\(prefix)-\(UUID().uuidString.prefix(8).lowercased()).test"
    }

    static func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ExtensionMockURLProtocol.self]
        return URLSession(configuration: config)
    }

    static func makeTempPaths() throws -> (root: URL, paths: ExtensionStoragePaths) {
        let root = FileManager.default.temporaryDirectory
            .appending(path: "ShioriExtTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        let paths = ExtensionStoragePaths(
            extensionsRoot: root.appending(path: "Extensions", directoryHint: .isDirectory),
            indexCacheDirectory: root.appending(path: "IndexCache", directoryHint: .isDirectory),
            kvStorageDirectory: root.appending(path: "KVStorage", directoryHint: .isDirectory)
        )
        try paths.prepareDirectories()
        return (root, paths)
    }

    static func makeSampleIndexJSON(
        repoName: String = "Test Repo",
        indexVersion: Int = 1,
        extensionID: String = "en.sample",
        versionName: String = "1.0.0",
        versionCode: Int = 10000,
        apiVersion: String = "1.0",
        minAppVersion: String = "1.0.0",
        entry: String = "bundles/en.sample-1.0.0.js",
        iconURL: String? = "icons/en.sample.png",
        sha256: String,
        issueURL: String? = "https://github.com/example/repo/issues"
    ) throws -> Data {
        var extDict: [String: Any] = [
            "id": extensionID,
            "name": "Sample Extension",
            "versionName": versionName,
            "versionCode": versionCode,
            "apiVersion": apiVersion,
            "minAppVersion": minAppVersion,
            "lang": "en",
            "nsfw": false,
            "supportsLatest": true,
            "allowInsecureHTTP": false,
            "baseUrl": "https://sample.test",
            "authors": ["tester"],
            "changelog": "Release \(versionName)",
            "entry": entry,
            "sha256": sha256
        ]
        if let iconURL {
            extDict["iconUrl"] = iconURL
        }
        let payload: [String: Any] = [
            "indexVersion": indexVersion,
            "name": repoName,
            "description": "Test repo description",
            "website": "https://github.com/example/repo",
            "issueUrl": issueURL as Any,
            "updatedAt": "2026-12-21T00:00:00Z",
            "extensions": [extDict]
        ]
        return try JSONSerialization.data(withJSONObject: payload)
    }
}
