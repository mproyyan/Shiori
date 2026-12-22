import Foundation
import ShioriCore
import ShioriJSRuntime
import ShioriReader

/// Per-source HTTP client injecting isolated cookies, custom headers, polite rate limiting, and image validation.
public final class SourceHTTPSession: Sendable {
    public let cookieStore: SourceCookieStore
    public let rateLimiter: PerSourceRateLimiter
    public let defaultUserAgent: String
    private let resolveDNSForSSRF: Bool
    private let urlSession: URLSession

    public init(
        cookieStore: SourceCookieStore,
        rateLimiter: PerSourceRateLimiter = PerSourceRateLimiter(),
        urlSession: URLSession = .shared,
        resolveDNSForSSRF: Bool = true,
        defaultUserAgent: String = "Shiori/1.0 (iOS)"
    ) {
        self.cookieStore = cookieStore
        self.rateLimiter = rateLimiter
        self.urlSession = urlSession
        self.resolveDNSForSSRF = resolveDNSForSSRF
        self.defaultUserAgent = defaultUserAgent
    }

    public func fetchData(
        url: URL,
        headers: [String: String] = [:],
        sourceID: String,
        allowInsecureHTTP: Bool = false
    ) async throws -> (Data, HTTPURLResponse) {
        let validator = URLValidator(allowInsecureHTTP: allowInsecureHTTP, resolveDNS: resolveDNSForSSRF)
        do {
            try validator.validate(url)
        } catch {
            throw SourceError.extensionBroken(error.localizedDescription)
        }

        try await rateLimiter.acquire(for: sourceID)

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 30.0
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue(defaultUserAgent, forHTTPHeaderField: "User-Agent")

        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        if let verifiedUA = cookieStore.userAgent(for: sourceID)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !verifiedUA.isEmpty {
            request.setValue(verifiedUA, forHTTPHeaderField: "User-Agent")
        }

        let cookies = cookieStore.cookies(for: url, sourceID: sourceID)
        if !cookies.isEmpty {
            let fields = HTTPCookie.requestHeaderFields(with: cookies)
            for (key, value) in fields {
                if let existing = request.value(forHTTPHeaderField: key), !existing.isEmpty {
                    request.setValue("\(existing); \(value)", forHTTPHeaderField: key)
                } else {
                    request.setValue(value, forHTTPHeaderField: key)
                }
            }
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await urlSession.data(for: request)
        } catch {
            throw SourceErrorClassifier.classify(error, requestURL: url)
        }

        guard let http = response as? HTTPURLResponse else {
            throw SourceError.httpStatus(code: -1, message: "Response was not HTTP.")
        }

        var normalizedHeaders: [String: String] = [:]
        for (key, value) in http.allHeaderFields {
            normalizedHeaders[String(describing: key)] = String(describing: value)
        }

        if let responseURL = http.url {
            let receivedCookies = HTTPCookie.cookies(withResponseHeaderFields: normalizedHeaders, for: responseURL)
            if !receivedCookies.isEmpty {
                cookieStore.syncCookies(receivedCookies, for: sourceID)
            }
        }

        if http.statusCode == 429 {
            let retryAfter = http.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init)
            if let retryAfter {
                await rateLimiter.recordRetryAfter(for: sourceID, seconds: retryAfter)
            }
            throw SourceError.rateLimited(retryAfterSeconds: retryAfter)
        }

        if !(200...299).contains(http.statusCode) {
            let preview = String(data: data.prefix(2048), encoding: .utf8)
            if SourceErrorClassifier.isChallengeResponse(
                statusCode: http.statusCode,
                headers: normalizedHeaders,
                bodyPreview: preview
            ) {
                throw SourceError.challengeRequired(url: http.url ?? url)
            }
            throw SourceError.httpStatus(code: http.statusCode, message: HTTPURLResponse.localizedString(forStatusCode: http.statusCode))
        }

        return (data, http)
    }

    public func fetchValidatedImage(
        request: ImageRequestDTO,
        sourceID: String,
        allowInsecureHTTP: Bool = false
    ) async throws -> Data {
        guard let url = URL(string: request.url) else {
            throw SourceError.extensionBroken("Invalid image URL: '\(request.url)'.")
        }
        let (data, _) = try await fetchData(
            url: url,
            headers: request.headers,
            sourceID: sourceID,
            allowInsecureHTTP: allowInsecureHTTP
        )
        guard ImageMagicValidator.isValidImage(data: data) else {
            throw SourceError.invalidImageData
        }
        return data
    }
}
