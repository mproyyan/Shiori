import Foundation
import ShioriCore
import ShioriJSRuntime
import Testing

@Suite("Security and SSRF Protection")
struct SecurityAndSSRFTests {
    @Test func urlValidatorBlocksPrivateLoopbackAndNonHTTPSchemes() {
        let validator = URLValidator(allowInsecureHTTP: false, resolveDNS: false)
        let blockedURLs = [
            "http://example.com/",
            "http://127.0.0.1/",
            "https://127.0.0.1/",
            "https://localhost/api",
            "https://printer.local/",
            "https://10.0.0.1/",
            "https://172.16.0.1/",
            "https://192.168.1.1/",
            "https://169.254.169.254/latest/meta-data/",
            "https://[::1]/",
            "https://[::ffff:127.0.0.1]/",
            "file:///etc/passwd",
            "ftp://example.com/file"
        ]

        for raw in blockedURLs {
            #expect(throws: RuntimeError.self) {
                _ = try validator.validate(raw)
            }
        }

        let publicURL = try? validator.validate("https://manga.example.com/page/1")
        #expect(publicURL != nil)
    }

    @Test func insecureHTTPRequiresBothManifestAndUserOptIn() async throws {
        let host = TestFixtures.uniqueHost(prefix: "http-optin")
        defer { MockURLProtocol.unregister(host: host) }

        MockURLProtocol.register(host: host) { _ in
            MockHTTPStub(statusCode: 200, headers: ["Content-Type": "text/plain"], body: "insecure-ok")
        }

        let runtime = JSRuntimeManager(configuration: TestFixtures.makeConfig())
        let script = """
        globalThis.ShioriExtension = {
          fetchPlain: async () => (await ShioriHost.http.request({ url: "http://\(host)/test" })).body
        };
        """

        // Manifest false + user false -> blocked
        let m1 = TestFixtures.makeManifest(id: "http.m1", allowInsecureHTTP: false)
        try await runtime.load(manifest: m1, script: script, allowInsecureHTTPByUser: false)
        do {
            _ = try await runtime.invoke(extensionID: m1.id, method: "fetchPlain", argumentsJSON: "[]")
            Issue.record("Expected networkBlocked")
        } catch let error as RuntimeError {
            if case .networkBlocked = error { } else { Issue.record("Unexpected: \(error)") }
        }
        await runtime.unload(extensionID: m1.id)

        // Manifest true + user false -> blocked
        let m2 = TestFixtures.makeManifest(id: "http.m2", allowInsecureHTTP: true)
        try await runtime.load(manifest: m2, script: script, allowInsecureHTTPByUser: false)
        do {
            _ = try await runtime.invoke(extensionID: m2.id, method: "fetchPlain", argumentsJSON: "[]")
            Issue.record("Expected networkBlocked")
        } catch let error as RuntimeError {
            if case .networkBlocked = error { } else { Issue.record("Unexpected: \(error)") }
        }
        await runtime.unload(extensionID: m2.id)

        // Manifest true + user true -> allowed
        let m3 = TestFixtures.makeManifest(id: "http.m3", allowInsecureHTTP: true)
        try await runtime.load(manifest: m3, script: script, allowInsecureHTTPByUser: true)
        let body = try await runtime.invoke(extensionID: m3.id, method: "fetchPlain", argumentsJSON: "[]")
        #expect(String(data: body, encoding: .utf8) == "\"insecure-ok\"")
        await runtime.unload(extensionID: m3.id)
    }

    @Test func publicToPrivateRedirectIsBlocked() async throws {
        let host = TestFixtures.uniqueHost(prefix: "ssrf-redirect")
        defer { MockURLProtocol.unregister(host: host) }

        MockURLProtocol.register(host: host) { _ in
            MockHTTPStub(
                statusCode: 302,
                headers: ["Location": "https://127.0.0.1/secret"],
                body: ""
            )
        }

        let runtime = JSRuntimeManager(configuration: TestFixtures.makeConfig())
        let manifest = TestFixtures.makeManifest()
        let script = """
        globalThis.ShioriExtension = {
          follow: async () => await ShioriHost.http.request({ url: "https://\(host)/start" })
        };
        """
        try await runtime.load(manifest: manifest, script: script)

        do {
            _ = try await runtime.invoke(extensionID: manifest.id, method: "follow", argumentsJSON: "[]")
            Issue.record("Expected networkBlocked on redirect to 127.0.0.1")
        } catch let error as RuntimeError {
            if case .networkBlocked = error {
                // expected
            } else {
                Issue.record("Unexpected error: \(error)")
            }
        }
        await runtime.unload(extensionID: manifest.id)
    }

    @Test func httpResponseSizeCapAndRequestBudgetAreEnforced() async throws {
        let host = TestFixtures.uniqueHost(prefix: "caps")
        defer { MockURLProtocol.unregister(host: host) }

        MockURLProtocol.register(host: host) { request in
            if request.url?.path == "/huge" {
                return MockHTTPStub(statusCode: 200, data: Data(repeating: 0x41, count: 4096))
            }
            return MockHTTPStub(statusCode: 200, headers: ["Content-Type": "text/plain"], body: "ok")
        }

        let runtime = JSRuntimeManager(
            configuration: TestFixtures.makeConfig(
                maxHTTPRequestsPerCall: 3,
                maxHTTPResponseBytes: 1024
            )
        )
        let manifest = TestFixtures.makeManifest()
        let script = """
        globalThis.ShioriExtension = {
          huge: async () => await ShioriHost.http.request({ url: "https://\(host)/huge" }),
          spam: async () => {
            for (let i = 0; i < 4; i++) {
              await ShioriHost.http.request({ url: "https://\(host)/ok?i=" + i });
            }
            return true;
          }
        };
        """
        try await runtime.load(manifest: manifest, script: script)

        do {
            _ = try await runtime.invoke(extensionID: manifest.id, method: "huge", argumentsJSON: "[]")
            Issue.record("Expected resourceLimitExceeded for oversized body")
        } catch let error as RuntimeError {
            if case .resourceLimitExceeded = error { } else { Issue.record("Unexpected: \(error)") }
        }

        do {
            _ = try await runtime.invoke(extensionID: manifest.id, method: "spam", argumentsJSON: "[]")
            Issue.record("Expected resourceLimitExceeded for request budget")
        } catch let error as RuntimeError {
            if case .resourceLimitExceeded = error { } else { Issue.record("Unexpected: \(error)") }
        }

        await runtime.unload(extensionID: manifest.id)
    }
}
