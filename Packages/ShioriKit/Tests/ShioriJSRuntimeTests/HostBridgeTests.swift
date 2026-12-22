import CommonCrypto
import Foundation
import ShioriCore
import ShioriJSRuntime
import Testing

@Suite("Host Bridges and ES2020 Shim")
struct HostBridgeTests {
    @Test func htmlBridgeParsesSelectorsAbsUrlAndAutoDisposes() async throws {
        let runtime = JSRuntimeManager(configuration: TestFixtures.makeConfig(maxActiveDOMDocuments: 8))
        let manifest = TestFixtures.makeManifest()

        let script = """
        globalThis.ShioriExtension = {
          parseSample: function() {
            const html = `
              <html><body>
                <div class="card">
                  <a href="/manga/1" class="title">Shiori <span>Extra</span></a>
                  <img data-src="covers/1.jpg" />
                </div>
                <div class="unclosed"><p>Recovered</div>
              </body></html>
            `;
            const doc = ShioriHost.html.parse(html, "https://manga.test/library/");
            const card = ShioriHost.html.selectFirst(doc, ".card");
            const link = ShioriHost.html.selectFirst(card, "a.title");
            const img = ShioriHost.html.selectFirst(card, "img");
            const recovered = ShioriHost.html.selectFirst(doc, ".unclosed p");
            return {
              text: ShioriHost.html.text(link),
              ownText: ShioriHost.html.ownText(link),
              href: ShioriHost.html.attr(link, "href"),
              absHref: ShioriHost.html.absUrl(link, "href"),
              imgAbs: ShioriHost.html.absUrl(img, "data-src"),
              outer: ShioriHost.html.html(recovered),
              inner: ShioriHost.html.innerHtml(recovered)
            };
          }
        };
        """
        try await runtime.load(manifest: manifest, script: script)
        let data = try await runtime.invoke(extensionID: manifest.id, method: "parseSample", argumentsJSON: "[]")
        let result = try JSONDecoder().decode([String: String].self, from: data)

        #expect(result["text"] == "Shiori Extra")
        #expect(result["ownText"] == "Shiori")
        #expect(result["href"] == "/manga/1")
        #expect(result["absHref"] == "https://manga.test/manga/1")
        #expect(result["imgAbs"] == "https://manga.test/library/covers/1.jpg")
        #expect(result["outer"] == "<p>Recovered</p>")
        #expect(result["inner"] == "Recovered")

        // Verify automatic disposal even though JS never called dispose().
        let counts = await runtime.activeDOMCounts(for: manifest.id)
        #expect(counts?.documents == 0)
        #expect(counts?.elements == 0)
        await runtime.unload(extensionID: manifest.id)
    }

    @Test func htmlBridgeEnforcesDocumentAndInputCaps() throws {
        let bridge = HTMLBridge(maxInputBytes: 64, maxActiveDocuments: 2)
        let d1 = try bridge.parse(html: "<p>1</p>")
        _ = try bridge.parse(html: "<p>2</p>")

        #expect(throws: RuntimeError.self) {
            _ = try bridge.parse(html: "<p>3</p>")
        }

        bridge.dispose(docID: d1)
        _ = try bridge.parse(html: "<p>4</p>")

        let oversized = String(repeating: "a", count: 128)
        #expect(throws: RuntimeError.self) {
            _ = try bridge.parse(html: oversized)
        }
        bridge.disposeAll()
        #expect(bridge.activeDocumentCount == 0)
    }

    @Test func cryptoBridgeMatchesKnownVectors() throws {
        #expect(try CryptoBridge.sha256("hello") == "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824")
        #expect(try CryptoBridge.md5("hello") == "5d41402abc4b2a76b9719d911017c592")
        #expect(
            try CryptoBridge.hmacSha256(key: "key", data: "The quick brown fox jumps over the lazy dog")
                == "f7bc83f430538424b13298e6aa6fb143ef4d59a14946175997479dbc2d1a3cd8"
        )

        let encoded = CryptoBridge.base64Encode("栞 Shiori")
        #expect(try CryptoBridge.base64Decode(encoded) == "栞 Shiori")

        // AES-128-CBC + PKCS7 round-trip test vector
        let key = Data("0123456789abcdef".utf8)
        let iv = Data("abcdef0123456789".utf8)
        let plaintext = Data("Shiori manga reader secret!".utf8)
        var cipher = Data(count: plaintext.count + kCCBlockSizeAES128)
        var outLen: size_t = 0
        let status = cipher.withUnsafeMutableBytes { outPtr in
            plaintext.withUnsafeBytes { inPtr in
                key.withUnsafeBytes { keyPtr in
                    iv.withUnsafeBytes { ivPtr in
                        CCCrypt(
                            CCOperation(kCCEncrypt),
                            CCAlgorithm(kCCAlgorithmAES),
                            CCOptions(kCCOptionPKCS7Padding),
                            keyPtr.baseAddress, key.count,
                            ivPtr.baseAddress,
                            inPtr.baseAddress, plaintext.count,
                            outPtr.baseAddress, plaintext.count + kCCBlockSizeAES128,
                            &outLen
                        )
                    }
                }
            }
        }
        #expect(status == kCCSuccess)
        cipher.removeSubrange(outLen..<cipher.count)

        let decrypted = try CryptoBridge.aesDecrypt(
            ciphertextBase64: cipher.base64EncodedString(),
            keyBase64: key.base64EncodedString(),
            ivBase64: iv.base64EncodedString(),
            mode: "cbc"
        )
        #expect(decrypted == "Shiori manga reader secret!")
    }

    @Test func storageBridgeIsolatesExtensionsAndEnforcesCap() async throws {
        let runtime = JSRuntimeManager(configuration: TestFixtures.makeConfig(maxStorageBytes: 64))
        let extA = TestFixtures.makeManifest(id: "storage.a")
        let extB = TestFixtures.makeManifest(id: "storage.b")

        let script = """
        globalThis.ShioriExtension = {
          set: (k, v) => { ShioriHost.storage.set(k, v); return ShioriHost.storage.keys(); },
          get: (k) => ShioriHost.storage.get(k),
          remove: (k) => { ShioriHost.storage.remove(k); return ShioriHost.storage.keys(); }
        };
        """
        try await runtime.load(manifest: extA, script: script)
        try await runtime.load(manifest: extB, script: script)

        _ = try await runtime.invoke(extensionID: extA.id, method: "set", argumentsJSON: #"["token","alpha"]"#)
        let fromB = try await runtime.invoke(extensionID: extB.id, method: "get", argumentsJSON: #"["token"]"#)
        #expect(String(data: fromB, encoding: .utf8) == "null")

        let bigValue = String(repeating: "x", count: 100)
        do {
            _ = try await runtime.invoke(extensionID: extA.id, method: "set", argumentsJSON: #"["big","\#(bigValue)"]"#)
            Issue.record("Expected resourceLimitExceeded")
        } catch let error as RuntimeError {
            if case .resourceLimitExceeded = error {
                // expected
            } else {
                Issue.record("Unexpected error: \(error)")
            }
        }

        let keysAfterRemove = try await runtime.invoke(extensionID: extA.id, method: "remove", argumentsJSON: #"["token"]"#)
        #expect(String(data: keysAfterRemove, encoding: .utf8) == "[]")

        await runtime.unload(extensionID: extA.id)
        await runtime.unload(extensionID: extB.id)
    }

    @Test func consoleLogsRingBufferCapsAtLimit() async throws {
        let runtime = JSRuntimeManager(configuration: TestFixtures.makeConfig(maxLogEntries: 5))
        let manifest = TestFixtures.makeManifest(id: "log.ring")

        let script = """
        globalThis.ShioriExtension = {
          emitLogs: function() {
            for (let i = 1; i <= 8; i++) {
              console.info("msg-" + i);
            }
            console.warn("warn-final");
            return true;
          }
        };
        """
        try await runtime.load(manifest: manifest, script: script)
        _ = try await runtime.invoke(extensionID: manifest.id, method: "emitLogs", argumentsJSON: "[]")

        let logs = await runtime.logs(for: manifest.id)
        #expect(logs.count == 5)
        #expect(logs.first?.message == "msg-5")
        #expect(logs.last?.message == "warn-final")
        #expect(logs.last?.level == .warn)
        await runtime.unload(extensionID: manifest.id)
    }

    @Test func es2020ShimAndFetchWork() async throws {
        let host = TestFixtures.uniqueHost(prefix: "shim")
        defer { MockURLProtocol.unregister(host: host) }

        MockURLProtocol.register(host: host) { _ in
            MockHTTPStub(
                statusCode: 200,
                headers: ["Content-Type": "application/json", "X-Custom": "ShioriOK"],
                body: #"{"ok":true,"title":"Shiori"}"#
            )
        }

        let runtime = JSRuntimeManager(configuration: TestFixtures.makeConfig())
        let manifest = TestFixtures.makeManifest()
        let script = """
        globalThis.ShioriExtension = {
          check: async function() {
            const url = new URL("/search?q=shiori&page=2", "https://\(host)/base/");
            url.searchParams.set("lang", "en");
            const enc = new TextEncoder().encode("栞");
            const dec = new TextDecoder().decode(enc);
            const b64 = btoa("hello");
            const raw = atob(b64);

            let timedOutValue = false;
            await new Promise((resolve) => {
              const cancelId = setTimeout(() => { timedOutValue = "wrong"; }, 5);
              clearTimeout(cancelId);
              setTimeout(() => { timedOutValue = true; resolve(); }, 10);
            });

            const res = await fetch(url.href);
            const json = await res.json();
            return {
              href: url.href,
              dec: dec,
              raw: raw,
              timedOutValue: timedOutValue,
              status: res.status,
              header: res.headers.get("x-custom"),
              title: json.title
            };
          }
        };
        """
        try await runtime.load(manifest: manifest, script: script)
        let data = try await runtime.invoke(extensionID: manifest.id, method: "check", argumentsJSON: "[]")
        struct Result: Decodable {
            let href: String
            let dec: String
            let raw: String
            let timedOutValue: Bool
            let status: Int
            let header: String?
            let title: String
        }
        let result = try JSONDecoder().decode(Result.self, from: data)
        #expect(result.href == "https://\(host)/search?q=shiori&page=2&lang=en")
        #expect(result.dec == "栞")
        #expect(result.raw == "hello")
        #expect(result.timedOutValue == true)
        #expect(result.status == 200)
        #expect(result.header == "ShioriOK")
        #expect(result.title == "Shiori")
        await runtime.unload(extensionID: manifest.id)
    }

    @Test func httpCookieJarIsIsolatedPerExtension() async throws {
        let host = TestFixtures.uniqueHost(prefix: "cookies")
        defer { MockURLProtocol.unregister(host: host) }

        MockURLProtocol.register(host: host) { request in
            if request.url?.path == "/login" {
                return MockHTTPStub(
                    statusCode: 200,
                    headers: ["Set-Cookie": "session=alpha; Path=/"],
                    body: "logged-in"
                )
            }
            let cookieHeader = request.value(forHTTPHeaderField: "Cookie") ?? ""
            return MockHTTPStub(statusCode: 200, headers: ["Content-Type": "text/plain"], body: cookieHeader)
        }

        let runtime = JSRuntimeManager(configuration: TestFixtures.makeConfig())
        let extA = TestFixtures.makeManifest(id: "cookie.a")
        let extB = TestFixtures.makeManifest(id: "cookie.b")

        let script = """
        globalThis.ShioriExtension = {
          call: async (path) => {
            const res = await ShioriHost.http.request({ url: "https://\(host)" + path });
            return res.body;
          }
        };
        """
        try await runtime.load(manifest: extA, script: script)
        try await runtime.load(manifest: extB, script: script)

        _ = try await runtime.invoke(extensionID: extA.id, method: "call", argumentsJSON: #"["/login"]"#)
        let alphaEcho = try await runtime.invoke(extensionID: extA.id, method: "call", argumentsJSON: #"["/whoami"]"#)
        let betaEcho = try await runtime.invoke(extensionID: extB.id, method: "call", argumentsJSON: #"["/whoami"]"#)

        #expect(String(data: alphaEcho, encoding: .utf8)?.contains("session=alpha") == true)
        #expect(String(data: betaEcho, encoding: .utf8)?.contains("session=alpha") == false)

        await runtime.unload(extensionID: extA.id)
        await runtime.unload(extensionID: extB.id)
    }

    @Test func httpBridgeOverridesUserAgentWithVerifiedWebViewUA() async throws {
        let host = TestFixtures.uniqueHost(prefix: "uaoverride")
        defer { MockURLProtocol.unregister(host: host) }

        MockURLProtocol.register(host: host) { request in
            let ua = request.value(forHTTPHeaderField: "User-Agent") ?? ""
            return MockHTTPStub(statusCode: 200, headers: ["Content-Type": "text/plain"], body: ua)
        }

        let webViewUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148 Safari/604.1"
        var config = TestFixtures.makeConfig()
        config.userAgentProvider = { sourceID in
            sourceID == "ua.verified" ? webViewUA : nil
        }

        let runtime = JSRuntimeManager(configuration: config)
        let verified = TestFixtures.makeManifest(id: "ua.verified")
        let defaultExt = TestFixtures.makeManifest(id: "ua.default")
        let script = """
        globalThis.ShioriExtension = {
          echoUA: async () => {
            const res = await ShioriHost.http.request({
              url: "https://\(host)/check",
              headers: { "User-Agent": "Shiori/1.0 (JS)" }
            });
            return res.body;
          }
        };
        """
        try await runtime.load(manifest: verified, script: script)
        try await runtime.load(manifest: defaultExt, script: script)

        let verifiedEcho = try await runtime.invoke(extensionID: verified.id, method: "echoUA", argumentsJSON: "[]")
        let defaultEcho = try await runtime.invoke(extensionID: defaultExt.id, method: "echoUA", argumentsJSON: "[]")

        #expect(String(data: verifiedEcho, encoding: .utf8) == #""\#(webViewUA)""#)
        #expect(String(data: defaultEcho, encoding: .utf8) == #""Shiori/1.0 (JS)""#)

        await runtime.unload(extensionID: verified.id)
        await runtime.unload(extensionID: defaultExt.id)
    }

    @Test func runtimePreservesExactChallengedURLWhenJSThrowsOn403Challenge() async throws {
        let host = TestFixtures.uniqueHost(prefix: "cfsearch")
        defer { MockURLProtocol.unregister(host: host) }

        MockURLProtocol.register(host: host) { request in
            if request.url?.path == "/api/search" {
                return MockHTTPStub(
                    statusCode: 403,
                    headers: ["cf-mitigated": "challenge", "server": "cloudflare"],
                    body: "<html><title>Just a moment...</title></html>"
                )
            }
            return MockHTTPStub(statusCode: 200, headers: ["Content-Type": "application/json"], body: "{}")
        }

        let runtime = JSRuntimeManager(configuration: TestFixtures.makeConfig())
        let manifest = TestFixtures.makeManifest(id: "cf.search")
        let script = """
        globalThis.ShioriExtension = {
          search: async () => {
            const res = await ShioriHost.http.request({
              url: "https://\(host)/api/search?q=naruto"
            });
            if (res.status < 200 || res.status >= 300) {
              throw new Error("API HTTP " + res.status);
            }
            return res.body;
          }
        };
        """
        try await runtime.load(manifest: manifest, script: script)

        let expectedURL = URL(string: "https://\(host)/api/search?q=naruto")!
        do {
            _ = try await runtime.invoke(extensionID: manifest.id, method: "search", argumentsJSON: "[]")
            Issue.record("Expected RuntimeError.challengeRequired")
        } catch let error as RuntimeError {
            #expect(error == .challengeRequired(url: expectedURL, statusCode: 403))
        }

        await runtime.unload(extensionID: manifest.id)
    }

    @Test func unverifiedSourceDoesNotInvokeWebViewFallbackTransport() async throws {
        let host = TestFixtures.uniqueHost(prefix: "wvf-unverified")
        defer { MockURLProtocol.unregister(host: host) }

        MockURLProtocol.register(host: host) { _ in
            MockHTTPStub(
                statusCode: 403,
                headers: ["cf-mitigated": "challenge", "server": "cloudflare"],
                body: "<html><title>Just a moment...</title></html>"
            )
        }

        final class Counter: @unchecked Sendable {
            private let lock = NSLock()
            var count = 0
            func bump() {
                lock.lock()
                count += 1
                lock.unlock()
            }
            var value: Int {
                lock.lock()
                defer { lock.unlock() }
                return count
            }
        }
        let counter = Counter()

        var config = TestFixtures.makeConfig()
        config.userAgentProvider = { _ in nil }
        config.verifiedWebViewTransport = { _, req in
            counter.bump()
            return HTTPBridgeResponse(status: 200, headers: [:], body: "{}", finalUrl: req.url)
        }

        let runtime = JSRuntimeManager(configuration: config)
        let manifest = TestFixtures.makeManifest(id: "wvf.unverified")
        let script = """
        globalThis.ShioriExtension = {
          search: async () => {
            const res = await ShioriHost.http.request({ url: "https://\(host)/api/search?q=test" });
            if (res.status < 200 || res.status >= 300) throw new Error("API HTTP " + res.status);
            return res.body;
          }
        };
        """
        try await runtime.load(manifest: manifest, script: script)

        let expectedURL = URL(string: "https://\(host)/api/search?q=test")!
        do {
            _ = try await runtime.invoke(extensionID: manifest.id, method: "search", argumentsJSON: "[]")
            Issue.record("Expected RuntimeError.challengeRequired")
        } catch let error as RuntimeError {
            #expect(error == .challengeRequired(url: expectedURL, statusCode: 403))
        }
        #expect(counter.value == 0)

        await runtime.unload(extensionID: manifest.id)
    }

    @Test func verifiedSourceFallsBackToWebViewTransportAndClearsChallengeOnSuccess() async throws {
        let host = TestFixtures.uniqueHost(prefix: "wvf-verified")
        defer { MockURLProtocol.unregister(host: host) }

        MockURLProtocol.register(host: host) { _ in
            MockHTTPStub(
                statusCode: 403,
                headers: ["cf-mitigated": "challenge", "server": "cloudflare"],
                body: "<html><title>Just a moment...</title></html>"
            )
        }

        final class Counter: @unchecked Sendable {
            private let lock = NSLock()
            var count = 0
            func bump() {
                lock.lock()
                count += 1
                lock.unlock()
            }
            var value: Int {
                lock.lock()
                defer { lock.unlock() }
                return count
            }
        }
        let counter = Counter()

        var config = TestFixtures.makeConfig()
        config.userAgentProvider = { _ in "Mozilla/5.0 (iPhone) Safari/604.1" }
        config.verifiedWebViewTransport = { sourceID, req in
            #expect(sourceID == "wvf.verified")
            counter.bump()
            return HTTPBridgeResponse(
                status: 200,
                headers: ["Content-Type": "application/json"],
                body: #"{"data":[{"title":"Maybe Meant to Be"}]}"#,
                finalUrl: req.url
            )
        }

        let runtime = JSRuntimeManager(configuration: config)
        let manifest = TestFixtures.makeManifest(id: "wvf.verified")
        let script = """
        globalThis.ShioriExtension = {
          search: async () => {
            const res = await ShioriHost.http.request({ url: "https://\(host)/api/search?q=maybe" });
            if (res.status < 200 || res.status >= 300) throw new Error("API HTTP " + res.status);
            return JSON.parse(res.body).data[0].title;
          }
        };
        """
        try await runtime.load(manifest: manifest, script: script)

        let data = try await runtime.invoke(extensionID: manifest.id, method: "search", argumentsJSON: "[]")
        #expect(String(data: data, encoding: .utf8) == #""Maybe Meant to Be""#)
        #expect(counter.value == 1)

        await runtime.unload(extensionID: manifest.id)
    }

    @Test func verifiedSourcePropagatesFallbackChallengeAndEnforcesSecurityLimits() async throws {
        let host = TestFixtures.uniqueHost(prefix: "wvf-limits")
        defer { MockURLProtocol.unregister(host: host) }

        MockURLProtocol.register(host: host) { _ in
            MockHTTPStub(
                statusCode: 403,
                headers: ["cf-mitigated": "challenge", "server": "cloudflare"],
                body: "<html><title>Just a moment...</title></html>"
            )
        }

        // 1. Fallback still returns 403 challenge -> propagate fallback URL.
        let fallbackURL = URL(string: "https://\(host)/challenge-redirect")!
        var challengeConfig = TestFixtures.makeConfig()
        challengeConfig.userAgentProvider = { _ in "Mozilla/5.0 (iPhone) Safari/604.1" }
        challengeConfig.verifiedWebViewTransport = { _, _ in
            HTTPBridgeResponse(
                status: 403,
                headers: ["cf-mitigated": "challenge"],
                body: "Just a moment...",
                finalUrl: fallbackURL.absoluteString
            )
        }

        let challengeRuntime = JSRuntimeManager(configuration: challengeConfig)
        let challengeManifest = TestFixtures.makeManifest(id: "wvf.still403")
        let script = """
        globalThis.ShioriExtension = {
          search: async () => {
            const res = await ShioriHost.http.request({ url: "https://\(host)/api/search" });
            if (res.status < 200 || res.status >= 300) throw new Error("API HTTP " + res.status);
            return res.body;
          }
        };
        """
        try await challengeRuntime.load(manifest: challengeManifest, script: script)
        do {
            _ = try await challengeRuntime.invoke(extensionID: challengeManifest.id, method: "search", argumentsJSON: "[]")
            Issue.record("Expected RuntimeError.challengeRequired from fallback")
        } catch let error as RuntimeError {
            #expect(error == .challengeRequired(url: fallbackURL, statusCode: 403))
        }
        await challengeRuntime.unload(extensionID: challengeManifest.id)

        // 2. SSRF finalUrl from fallback is rejected.
        var ssrfConfig = TestFixtures.makeConfig()
        ssrfConfig.userAgentProvider = { _ in "Mozilla/5.0 (iPhone) Safari/604.1" }
        ssrfConfig.verifiedWebViewTransport = { _, _ in
            HTTPBridgeResponse(status: 200, headers: [:], body: "ok", finalUrl: "http://127.0.0.1/secret")
        }
        let ssrfBridge = HTTPBridge(
            sourceID: "wvf.ssrf",
            validator: URLValidator(allowInsecureHTTP: false, resolveDNS: false),
            userAgentProvider: ssrfConfig.userAgentProvider,
            verifiedWebViewTransport: ssrfConfig.verifiedWebViewTransport,
            configurationFactory: ssrfConfig.urlSessionConfigurationFactory
        )
        defer { ssrfBridge.invalidate() }
        do {
            _ = try await ssrfBridge.request(HTTPBridgeRequest(url: "https://\(host)/api/search"))
            Issue.record("Expected SSRF networkBlocked error")
        } catch let error as RuntimeError {
            if case .networkBlocked = error {
                // expected
            } else {
                Issue.record("Expected networkBlocked, got \(error)")
            }
        }

        // 3. Oversized body from fallback is rejected.
        let sizeBridge = HTTPBridge(
            sourceID: "wvf.size",
            validator: URLValidator(allowInsecureHTTP: false, resolveDNS: false),
            maxResponseBytes: 16,
            userAgentProvider: { _ in "Mozilla/5.0 (iPhone) Safari/604.1" },
            verifiedWebViewTransport: { _, req in
                HTTPBridgeResponse(status: 200, headers: [:], body: String(repeating: "x", count: 64), finalUrl: req.url)
            },
            configurationFactory: ssrfConfig.urlSessionConfigurationFactory
        )
        defer { sizeBridge.invalidate() }
        do {
            _ = try await sizeBridge.request(HTTPBridgeRequest(url: "https://\(host)/api/search"))
            Issue.record("Expected resourceLimitExceeded error")
        } catch let error as RuntimeError {
            if case .resourceLimitExceeded = error {
                // expected
            } else {
                Issue.record("Expected resourceLimitExceeded, got \(error)")
            }
        }
    }
}
