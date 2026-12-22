import CryptoKit
import Foundation
import ShioriExtensions
import ShioriJSRuntime
import WebKit

/// Manages per-source isolated `WKWebsiteDataStore` instances shared between `ChallengeWebViewSheet`
/// and a WebKit `fetch()` HTTP fallback transport for Cloudflare-protected endpoints.
@MainActor
final class WebViewSessionManager {
    static let shared = WebViewSessionManager(useInMemory: false)

    let useInMemory: Bool
    private var inMemoryStores: [String: WKWebsiteDataStore] = [:]
    private var cachedWebViews: [String: WKWebView] = [:]
    private var activeSources: Set<String> = []
    private var waiters: [String: [CheckedContinuation<Void, Never>]] = [:]

    private static let forbiddenFetchHeaders: Set<String> = [
        "user-agent",
        "referer",
        "host",
        "cookie",
        "origin",
        "content-length",
        "connection",
        "accept-encoding",
        "sec-fetch-dest",
        "sec-fetch-mode",
        "sec-fetch-site",
        "sec-fetch-user"
    ]

    init(useInMemory: Bool) {
        self.useInMemory = useInMemory
    }

    /// Deterministic RFC 4122 v5 UUID derived from `sourceID` so each extension has an isolated persistent WebKit store.
    static func storeIdentifier(for sourceID: String) -> UUID {
        let input = Data("com.mproyyan.Shiori.webview.\(sourceID)".utf8)
        let digest = Array(SHA256.hash(data: input))
        var bytes: uuid_t = (
            digest[0], digest[1], digest[2], digest[3],
            digest[4], digest[5], digest[6], digest[7],
            digest[8], digest[9], digest[10], digest[11],
            digest[12], digest[13], digest[14], digest[15]
        )
        // Set version 5 (0101) and RFC 4122 variant (10xx).
        bytes.6 = (bytes.6 & 0x0F) | 0x50
        bytes.8 = (bytes.8 & 0x3F) | 0x80
        return UUID(uuid: bytes)
    }

    /// Strips Fetch-forbidden headers (case-insensitive) so `WKWebView` sends authentic browser headers.
    static func sanitizedFetchHeaders(_ headers: [String: String]?) -> [String: String] {
        guard let headers, !headers.isEmpty else { return [:] }
        var result: [String: String] = [:]
        for (key, value) in headers {
            if !forbiddenFetchHeaders.contains(key.lowercased()) {
                result[key] = value
            }
        }
        return result
    }

    func dataStore(for sourceID: String) -> WKWebsiteDataStore {
        if useInMemory {
            if let existing = inMemoryStores[sourceID] {
                return existing
            }
            let created = WKWebsiteDataStore.nonPersistent()
            inMemoryStores[sourceID] = created
            return created
        }
        return WKWebsiteDataStore(forIdentifier: Self.storeIdentifier(for: sourceID))
    }

    func invalidateCachedWebView(for sourceID: String) {
        if let webView = cachedWebViews.removeValue(forKey: sourceID) {
            webView.stopLoading()
            webView.navigationDelegate = nil
        }
    }

    func clearSource(_ sourceID: String) async {
        invalidateCachedWebView(for: sourceID)
        if useInMemory {
            inMemoryStores.removeValue(forKey: sourceID)
        } else {
            let identifier = Self.storeIdentifier(for: sourceID)
            try? await WKWebsiteDataStore.remove(forIdentifier: identifier)
        }
    }

    func performRequest(
        sourceID: String,
        request: HTTPBridgeRequest,
        cookieStore: SourceCookieStore
    ) async throws -> HTTPBridgeResponse {
        guard let targetURL = URL(string: request.url),
              let scheme = targetURL.scheme?.lowercased(),
              (scheme == "https" || scheme == "http"),
              let host = targetURL.host else {
            throw RuntimeError.networkBlocked(reason: "Invalid URL for WebView fallback transport.")
        }

        let originURL = Self.originURL(for: targetURL, scheme: scheme, host: host)
        let timeoutSeconds: TimeInterval
        if let timeoutMs = request.timeoutMs, timeoutMs > 0 {
            timeoutSeconds = min(TimeInterval(timeoutMs) / 1000.0, 30.0)
        } else {
            timeoutSeconds = 15.0
        }

        await acquireLock(for: sourceID)
        defer { releaseLock(for: sourceID) }

        let store = dataStore(for: sourceID)
        let webView = obtainWebView(for: sourceID, dataStore: store, cookieStore: cookieStore)

        if !Self.hasMatchingOrigin(webView.url, scheme: scheme, host: host, port: targetURL.port) {
            let navResult = await navigateToOrigin(
                webView: webView,
                originURL: originURL,
                allowedHost: host,
                timeoutSeconds: min(timeoutSeconds, 12.0)
            )
            switch navResult {
            case .challenge(let statusCode, let headers):
                return HTTPBridgeResponse(
                    status: statusCode,
                    headers: headers,
                    body: "",
                    finalUrl: request.url
                )
            case .failed(let message):
                throw TransportFailure(message: message)
            case .loaded:
                break
            }
        }

        let method = (request.method ?? "GET").uppercased()
        let sanitizedHeaders = Self.sanitizedFetchHeaders(request.headers)
        let bodyValue: Any = (method == "POST" ? (request.body ?? "") : NSNull())
        let redirectMode = (request.followRedirects ?? true) ? "follow" : "manual"
        let timeoutMs = Int(max(1000, timeoutSeconds * 1000))

        let jsScript = """
        const controller = new AbortController();
        const timer = setTimeout(() => controller.abort(), timeoutMs);
        try {
          const opts = {
            method,
            headers,
            credentials: "include",
            redirect: redirectMode,
            signal: controller.signal
          };
          if (body !== null && method === "POST") {
            opts.body = body;
          }
          const res = await fetch(url, opts);
          const text = await res.text();
          const outHeaders = {};
          res.headers.forEach((value, key) => { outHeaders[key] = value; });
          return {
            status: res.status,
            headers: outHeaders,
            body: text,
            finalUrl: res.url || url
          };
        } finally {
          clearTimeout(timer);
        }
        """

        let rawResult = try await webView.callAsyncJavaScript(
            jsScript,
            arguments: [
                "url": request.url,
                "method": method,
                "headers": sanitizedHeaders,
                "body": bodyValue,
                "redirectMode": redirectMode,
                "timeoutMs": timeoutMs
            ],
            in: nil,
            contentWorld: .page
        )

        guard let dict = rawResult as? [String: Any],
              let status = (dict["status"] as? NSNumber)?.intValue else {
            throw TransportFailure(message: "WebView fetch returned an unexpected payload.")
        }

        let rawHeaders = dict["headers"] as? [String: Any] ?? [:]
        var normalizedHeaders: [String: String] = [:]
        for (key, value) in rawHeaders {
            normalizedHeaders[key] = String(describing: value)
        }
        let responseBody = dict["body"] as? String ?? ""
        let finalUrl = (dict["finalUrl"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? request.url

        let allCookies = await store.httpCookieStore.allCookies()
        if !allCookies.isEmpty {
            cookieStore.syncCookies(allCookies, for: sourceID)
        }

        return HTTPBridgeResponse(
            status: status,
            headers: normalizedHeaders,
            body: responseBody,
            finalUrl: finalUrl
        )
    }

    // MARK: - Private Helpers

    private struct TransportFailure: Error {
        let message: String
    }

    private enum OriginNavigationResult {
        case loaded
        case challenge(statusCode: Int, headers: [String: String])
        case failed(String)
    }

    private func acquireLock(for sourceID: String) async {
        guard activeSources.contains(sourceID) else {
            activeSources.insert(sourceID)
            return
        }
        await withCheckedContinuation { continuation in
            waiters[sourceID, default: []].append(continuation)
        }
    }

    private func releaseLock(for sourceID: String) {
        if var queue = waiters[sourceID], !queue.isEmpty {
            let next = queue.removeFirst()
            if queue.isEmpty {
                waiters.removeValue(forKey: sourceID)
            } else {
                waiters[sourceID] = queue
            }
            next.resume()
        } else {
            activeSources.remove(sourceID)
        }
    }

    private func obtainWebView(
        for sourceID: String,
        dataStore: WKWebsiteDataStore,
        cookieStore: SourceCookieStore
    ) -> WKWebView {
        if let existing = cachedWebViews[sourceID] {
            if let savedUA = cookieStore.userAgent(for: sourceID), existing.customUserAgent != savedUA {
                existing.customUserAgent = savedUA
            }
            return existing
        }

        let config = WKWebViewConfiguration()
        config.websiteDataStore = dataStore
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: config)
        if let savedUA = cookieStore.userAgent(for: sourceID) {
            webView.customUserAgent = savedUA
        }
        cachedWebViews[sourceID] = webView
        return webView
    }

    private func navigateToOrigin(
        webView: WKWebView,
        originURL: URL,
        allowedHost: String,
        timeoutSeconds: TimeInterval
    ) async -> OriginNavigationResult {
        let delegate = OriginNavigationDelegate(allowedHost: allowedHost)
        webView.navigationDelegate = delegate

        let result: OriginNavigationResult = await withCheckedContinuation { continuation in
            delegate.setContinuation(continuation)
            let timeoutTask = Task { @MainActor in
                do {
                    try await Task.sleep(for: .seconds(timeoutSeconds))
                } catch {
                    return
                }
                webView.stopLoading()
                delegate.finish(.failed("Timed out warming WebView origin."))
            }
            delegate.timeoutTask = timeoutTask
            webView.load(URLRequest(url: originURL))
        }

        delegate.timeoutTask?.cancel()
        if webView.navigationDelegate === delegate {
            webView.navigationDelegate = nil
        }
        return result
    }

    private static func originURL(for url: URL, scheme: String, host: String) -> URL {
        var components = URLComponents()
        components.scheme = scheme
        components.host = host
        components.port = url.port
        components.path = "/"
        return components.url ?? url
    }

    private static func hasMatchingOrigin(_ currentURL: URL?, scheme: String, host: String, port: Int?) -> Bool {
        guard let currentURL,
              currentURL.scheme?.lowercased() == scheme,
              currentURL.host?.lowercased() == host.lowercased() else {
            return false
        }
        let defaultPort = scheme == "https" ? 443 : 80
        return (currentURL.port ?? defaultPort) == (port ?? defaultPort)
    }

    private final class OriginNavigationDelegate: NSObject, WKNavigationDelegate {
        private let allowedHost: String
        private var continuation: CheckedContinuation<OriginNavigationResult, Never>?
        var timeoutTask: Task<Void, Never>?

        init(allowedHost: String) {
            self.allowedHost = allowedHost.lowercased()
        }

        func setContinuation(_ continuation: CheckedContinuation<OriginNavigationResult, Never>) {
            self.continuation = continuation
        }

        func finish(_ result: OriginNavigationResult) {
            guard let cont = continuation else { return }
            continuation = nil
            timeoutTask?.cancel()
            cont.resume(returning: result)
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
        ) {
            guard navigationAction.targetFrame?.isMainFrame == true else {
                decisionHandler(.allow)
                return
            }
            guard let url = navigationAction.request.url,
                  let scheme = url.scheme?.lowercased(),
                  (scheme == "https" || scheme == "http"),
                  let host = url.host?.lowercased(),
                  host == allowedHost || host.hasSuffix(".\(allowedHost)") else {
                decisionHandler(.cancel)
                finish(.failed("Blocked cross-host redirect during WebView origin load."))
                return
            }
            decisionHandler(.allow)
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationResponse: WKNavigationResponse,
            decisionHandler: @escaping @MainActor @Sendable (WKNavigationResponsePolicy) -> Void
        ) {
            guard navigationResponse.isForMainFrame,
                  let http = navigationResponse.response as? HTTPURLResponse else {
                decisionHandler(.allow)
                return
            }
            if http.statusCode == 403 || http.statusCode == 503 {
                var normalizedHeaders: [String: String] = [:]
                for (key, value) in http.allHeaderFields {
                    normalizedHeaders[String(describing: key)] = String(describing: value)
                }
                let isChallenge = normalizedHeaders.contains { key, value in
                    let k = key.lowercased()
                    let v = value.lowercased()
                    return (k == "cf-mitigated" && v.contains("challenge"))
                        || (k == "server" && v.contains("ddos-guard"))
                }
                if isChallenge {
                    decisionHandler(.cancel)
                    finish(.challenge(statusCode: http.statusCode, headers: normalizedHeaders))
                    return
                }
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            finish(.loaded)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            finish(.failed(error.localizedDescription))
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            finish(.failed(error.localizedDescription))
        }
    }
}
