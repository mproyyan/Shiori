import Foundation
import ShioriCore
import ShioriJSRuntime

struct MockHTTPStub: Sendable {
    let statusCode: Int
    let headers: [String: String]
    let body: Data

    init(
        statusCode: Int = 200,
        headers: [String: String] = ["Content-Type": "text/html; charset=utf-8"],
        body: String
    ) {
        self.statusCode = statusCode
        self.headers = headers
        self.body = Data(body.utf8)
    }

    init(
        statusCode: Int = 200,
        headers: [String: String] = [:],
        data: Data
    ) {
        self.statusCode = statusCode
        self.headers = headers
        self.body = data
    }
}

/// Thread-safe `URLProtocol` router keyed by hostname so parallel Swift Testing tests stay isolated.
final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) -> MockHTTPStub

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

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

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

        if (300...399).contains(stub.statusCode),
           let location = stub.headers.first(where: { $0.key.lowercased() == "location" })?.value,
           let redirectURL = URL(string: location, relativeTo: url)?.absoluteURL {
            var redirectRequest = URLRequest(url: redirectURL)
            redirectRequest.httpMethod = "GET"
            client?.urlProtocol(self, wasRedirectedTo: redirectRequest, redirectResponse: response)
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

enum TestFixtures {
    static func makeManifest(
        id: String = "test.source.\(UUID().uuidString.lowercased())",
        name: String = "Test Source",
        apiVersion: String = "1.0",
        allowInsecureHTTP: Bool = false,
        baseURL: String = "https://example.test"
    ) -> ExtensionManifestDTO {
        ExtensionManifestDTO(
            id: id,
            name: name,
            versionName: "1.0.0",
            versionCode: 10000,
            apiVersion: apiVersion,
            minAppVersion: "1.0.0",
            lang: "en",
            nsfw: false,
            supportsLatest: true,
            allowInsecureHTTP: allowInsecureHTTP,
            baseURL: baseURL,
            authors: ["Shiori Tests"],
            changelog: "Initial test fixture"
        )
    }

    static func makeConfig(
        defaultTimeoutSeconds: TimeInterval = 5.0,
        maxTimeoutSeconds: TimeInterval = 15.0,
        maxHTTPRequestsPerCall: Int = 20,
        maxHTTPResponseBytes: Int = 10 * 1024 * 1024,
        maxHTMLInputBytes: Int = 5 * 1024 * 1024,
        maxActiveDOMDocuments: Int = 8,
        maxStorageBytes: Int = 1 * 1024 * 1024,
        maxLogEntries: Int = 500,
        idleEvictionSeconds: TimeInterval = 300.0,
        storageDirectory: URL? = nil
    ) -> RuntimeConfiguration {
        RuntimeConfiguration(
            hostVersion: "1.0.0",
            supportedAPIVersion: SemanticVersion(major: 1, minor: 0, patch: 0),
            defaultTimeoutSeconds: defaultTimeoutSeconds,
            maxTimeoutSeconds: maxTimeoutSeconds,
            maxHTTPRequestsPerCall: maxHTTPRequestsPerCall,
            maxHTTPResponseBytes: maxHTTPResponseBytes,
            maxHTMLInputBytes: maxHTMLInputBytes,
            maxActiveDOMDocuments: maxActiveDOMDocuments,
            maxStorageBytes: maxStorageBytes,
            maxLogEntries: maxLogEntries,
            idleEvictionSeconds: idleEvictionSeconds,
            storageDirectory: storageDirectory,
            resolveDNSForSSRF: false,
            urlSessionConfigurationFactory: {
                let cfg = URLSessionConfiguration.ephemeral
                cfg.protocolClasses = [MockURLProtocol.self]
                return cfg
            }
        )
    }

    static func uniqueHost(prefix: String = "mock") -> String {
        "\(prefix)-\(UUID().uuidString.prefix(8).lowercased()).test"
    }

    static func makeTempDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "ShioriJSRuntimeTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}
