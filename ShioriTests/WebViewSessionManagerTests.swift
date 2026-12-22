import Foundation
import ShioriExtensions
import Testing
@testable import Shiori

@MainActor
@Suite("WebViewSessionManager")
struct WebViewSessionManagerTests {
    @Test("Generates deterministic, unique RFC 4122 v5 UUIDs per sourceID")
    func deterministicStoreIdentifiers() {
        let first = WebViewSessionManager.storeIdentifier(for: "en.comick")
        let second = WebViewSessionManager.storeIdentifier(for: "en.comick")
        let other = WebViewSessionManager.storeIdentifier(for: "en.atsumaru")

        #expect(first == second)
        #expect(first != other)

        // Check RFC 4122 version (5) and variant (10xx).
        let bytes = withUnsafeBytes(of: first.uuid) { Array($0) }
        #expect((bytes[6] & 0xF0) == 0x50)
        #expect((bytes[8] & 0xC0) == 0x80)
    }

    @Test("Strips browser-forbidden fetch headers case-insensitively while preserving safe headers")
    func sanitizesForbiddenFetchHeaders() {
        let sanitized = WebViewSessionManager.sanitizedFetchHeaders([
            "User-Agent": "Shiori/1.0",
            "referer": "https://comick.live/",
            "HOST": "comick.live",
            "Cookie": "cf_clearance=abc",
            "Origin": "https://comick.live",
            "Content-Length": "42",
            "Connection": "keep-alive",
            "Accept-Encoding": "gzip",
            "Sec-Fetch-Dest": "empty",
            "Sec-Fetch-Mode": "cors",
            "Sec-Fetch-Site": "same-origin",
            "Sec-Fetch-User": "?1",
            "Accept": "application/json",
            "Content-Type": "application/json",
            "X-Custom-Header": "value"
        ])

        #expect(sanitized == [
            "Accept": "application/json",
            "Content-Type": "application/json",
            "X-Custom-Header": "value"
        ])
    }

    @Test("Clear handler removes isolated in-memory WebKit store when cookies are cleared")
    func clearHandlerIntegration() async {
        let manager = WebViewSessionManager(useInMemory: true)
        let cookieStore = SourceCookieStore()
        cookieStore.addClearHandler { sourceID in
            Task { @MainActor in
                await manager.clearSource(sourceID)
            }
        }

        let storeBefore = manager.dataStore(for: "en.comick")
        let sameStore = manager.dataStore(for: "en.comick")
        #expect(storeBefore === sameStore)

        cookieStore.clearCookies(for: "en.comick")
        try? await Task.sleep(for: .milliseconds(50))

        let storeAfter = manager.dataStore(for: "en.comick")
        #expect(storeBefore !== storeAfter)
    }
}
