import Foundation

/// Per-source isolated HTTP bridge enforcing SSRF protection, redirect re-validation, request budgets, and body size caps.
public final class HTTPBridge: @unchecked Sendable {
    public let sourceID: String
    public let validator: URLValidator
    public let maxRequestsPerCall: Int
    public let maxResponseBytes: Int
    public let defaultTimeoutSeconds: TimeInterval

    struct RecordedChallenge: Sendable {
        let url: URL
        let statusCode: Int
        let isExplicitChallenge: Bool
    }

    private let lock = NSLock()
    private var requestsInCurrentCall = 0
    private var session: URLSession!
    private let delegate: SessionDelegate
    private let cookieStorage: HTTPCookieStorage
    private let userAgentProvider: (@Sendable (String) -> String?)?
    private let verifiedWebViewTransport: (@Sendable (String, HTTPBridgeRequest) async throws -> HTTPBridgeResponse)?

    public init(
        sourceID: String,
        validator: URLValidator,
        maxRequestsPerCall: Int = 20,
        maxResponseBytes: Int = 10 * 1024 * 1024,
        defaultTimeoutSeconds: TimeInterval = 15.0,
        cookieStorage: HTTPCookieStorage? = nil,
        userAgentProvider: (@Sendable (String) -> String?)? = nil,
        verifiedWebViewTransport: (@Sendable (String, HTTPBridgeRequest) async throws -> HTTPBridgeResponse)? = nil,
        configurationFactory: (@Sendable () -> URLSessionConfiguration)? = nil
    ) {
        self.sourceID = sourceID
        self.validator = validator
        self.maxRequestsPerCall = max(1, maxRequestsPerCall)
        self.maxResponseBytes = max(1, maxResponseBytes)
        self.defaultTimeoutSeconds = max(0.1, defaultTimeoutSeconds)
        self.userAgentProvider = userAgentProvider
        self.verifiedWebViewTransport = verifiedWebViewTransport

        let config = configurationFactory?() ?? URLSessionConfiguration.ephemeral
        if let cookieStorage {
            config.httpCookieStorage = cookieStorage
            self.cookieStorage = cookieStorage
        } else {
            let isolatedStorage = URLSessionConfiguration.ephemeral.httpCookieStorage
            if let configured = config.httpCookieStorage, configured !== HTTPCookieStorage.shared {
                self.cookieStorage = configured
            } else if let isolatedStorage {
                config.httpCookieStorage = isolatedStorage
                self.cookieStorage = isolatedStorage
            } else {
                self.cookieStorage = .shared
            }
        }
        config.httpShouldSetCookies = true
        config.httpCookieAcceptPolicy = .onlyFromMainDocumentDomain
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil

        self.delegate = SessionDelegate(
            validator: validator,
            cookieStorage: self.cookieStorage,
            maxResponseBytes: self.maxResponseBytes
        )
        self.session = URLSession(configuration: config, delegate: self.delegate, delegateQueue: nil)
    }

    /// Exposes the isolated cookie storage for unit tests and inspection.
    var activeCookieStorage: HTTPCookieStorage {
        cookieStorage
    }

    /// Exposes the most recent 403/503 challenge metadata observed during the current extension call.
    var lastRecordedChallenge: RecordedChallenge? {
        delegate.lastRecordedChallenge
    }

    public func resetCallBudget() {
        lock.lock()
        requestsInCurrentCall = 0
        lock.unlock()
        delegate.resetRecordedChallenge()
    }

    public func request(_ request: HTTPBridgeRequest) async throws -> HTTPBridgeResponse {
        try consumeRequestBudget()

        let method = (request.method ?? "GET").uppercased()
        guard method == "GET" || method == "POST" || method == "HEAD" else {
            throw RuntimeError.invalidBridgeArguments("Unsupported HTTP method '\(method)'. Allowed: GET, POST, HEAD.")
        }

        let url = try validator.validate(request.url)

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = method
        let timeout: TimeInterval
        if let timeoutMs = request.timeoutMs, timeoutMs > 0 {
            timeout = min(TimeInterval(timeoutMs) / 1000.0, 30.0)
        } else {
            timeout = defaultTimeoutSeconds
        }
        urlRequest.timeoutInterval = timeout

        if let headers = request.headers {
            for (key, value) in headers {
                urlRequest.setValue(value, forHTTPHeaderField: key)
            }
        }
        if let verifiedUA = userAgentProvider?(sourceID)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !verifiedUA.isEmpty {
            urlRequest.setValue(verifiedUA, forHTTPHeaderField: "User-Agent")
        }
        // Explicitly attach cookies from this bridge's isolated cookie jar (works identically for live HTTP and URLProtocol).
        if let storedCookies = cookieStorage.cookies(for: url), !storedCookies.isEmpty {
            let cookieFields = HTTPCookie.requestHeaderFields(with: storedCookies)
            for (key, value) in cookieFields {
                if let existing = urlRequest.value(forHTTPHeaderField: key), !existing.isEmpty {
                    urlRequest.setValue("\(existing); \(value)", forHTTPHeaderField: key)
                } else {
                    urlRequest.setValue(value, forHTTPHeaderField: key)
                }
            }
        }
        if let body = request.body, method == "POST" {
            urlRequest.httpBody = Data(body.utf8)
        }

        let followRedirects = request.followRedirects ?? true
        let encodingName = request.encoding

        let response = try await withCheckedThrowingContinuation { continuation in
            let task = session.dataTask(with: urlRequest)
            delegate.register(
                taskID: task.taskIdentifier,
                followRedirects: followRedirects,
                encodingName: encodingName,
                continuation: continuation
            )
            task.resume()
        }

        if (response.status == 403 || response.status == 503),
           let verifiedWebViewTransport,
           let verifiedUA = userAgentProvider?(sourceID)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !verifiedUA.isEmpty {
            let fallback: HTTPBridgeResponse
            do {
                fallback = try await verifiedWebViewTransport(sourceID, request)
            } catch let runtimeError as RuntimeError {
                throw runtimeError
            } catch {
                return response
            }

            if !fallback.finalUrl.isEmpty {
                _ = try validator.validate(fallback.finalUrl)
            }
            guard fallback.body.utf8.count <= maxResponseBytes else {
                throw RuntimeError.resourceLimitExceeded(
                    "HTTP response exceeds maximum allowed size of \(maxResponseBytes) bytes."
                )
            }

            delegate.resetRecordedChallenge()
            if fallback.status == 403 || fallback.status == 503,
               let challengedURL = URL(string: fallback.finalUrl) ?? URL(string: request.url) {
                delegate.recordChallengeIfNeeded(
                    statusCode: fallback.status,
                    url: challengedURL,
                    headers: fallback.headers,
                    body: fallback.body
                )
            }
            return fallback
        }

        return response
    }

    public func cancelAllRequests() {
        session.getAllTasks { tasks in
            for task in tasks {
                task.cancel()
            }
        }
    }

    public func invalidate() {
        session.invalidateAndCancel()
    }

    private func consumeRequestBudget() throws {
        lock.lock()
        defer { lock.unlock() }
        guard requestsInCurrentCall < maxRequestsPerCall else {
            throw RuntimeError.resourceLimitExceeded(
                "Exceeded maximum of \(maxRequestsPerCall) HTTP requests per extension call."
            )
        }
        requestsInCurrentCall += 1
    }

    static func decodeBody(_ data: Data, encodingName: String?) -> String {
        guard !data.isEmpty else { return "" }

        if let requested = encodingName?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           !requested.isEmpty {
            if let encoding = stringEncoding(forName: requested),
               let decoded = String(data: data, encoding: encoding) {
                return decoded
            }
        }

        if let utf8 = String(data: data, encoding: .utf8) {
            return utf8
        }
        return String(data: data, encoding: .isoLatin1) ?? ""
    }

    private static func stringEncoding(forName name: String) -> String.Encoding? {
        switch name {
        case "utf-8", "utf8":
            return .utf8
        case "shift_jis", "shift-jis", "sjis":
            return .shiftJIS
        case "euc-jp", "eucjp":
            return .japaneseEUC
        case "iso-8859-1", "latin1", "latin-1":
            return .isoLatin1
        case "windows-1252", "cp1252":
            return .windowsCP1252
        case "ascii", "us-ascii":
            return .ascii
        default:
            let cfEncoding = CFStringConvertIANACharSetNameToEncoding(name as CFString)
            guard cfEncoding != kCFStringEncodingInvalidId else { return nil }
            let nsEncoding = CFStringConvertEncodingToNSStringEncoding(cfEncoding)
            return String.Encoding(rawValue: nsEncoding)
        }
    }
}

private final class SessionDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private struct TaskState {
        let followRedirects: Bool
        let encodingName: String?
        let continuation: CheckedContinuation<HTTPBridgeResponse, Error>
        var buffer = Data()
        var response: HTTPURLResponse?
        var overrideError: Error?
    }

    private let validator: URLValidator
    private let cookieStorage: HTTPCookieStorage
    private let maxResponseBytes: Int
    private let lock = NSLock()
    private var tasks: [Int: TaskState] = [:]
    private var recordedChallenge: HTTPBridge.RecordedChallenge?

    init(validator: URLValidator, cookieStorage: HTTPCookieStorage, maxResponseBytes: Int) {
        self.validator = validator
        self.cookieStorage = cookieStorage
        self.maxResponseBytes = maxResponseBytes
    }

    var lastRecordedChallenge: HTTPBridge.RecordedChallenge? {
        lock.lock()
        defer { lock.unlock() }
        return recordedChallenge
    }

    func resetRecordedChallenge() {
        lock.lock()
        recordedChallenge = nil
        lock.unlock()
    }

    func recordChallengeIfNeeded(
        statusCode: Int,
        url: URL,
        headers: [String: String],
        body: String
    ) {
        guard statusCode == 403 || statusCode == 503 else { return }
        let bodyPreview = String(body.prefix(2048))
        let isExplicit = Self.isExplicitChallenge(
            headers: headers,
            bodyPreview: bodyPreview
        )
        lock.lock()
        // Preserve explicit anti-bot challenges over generic 403/503 responses in the same call.
        if isExplicit || recordedChallenge?.isExplicitChallenge != true {
            recordedChallenge = HTTPBridge.RecordedChallenge(
                url: url,
                statusCode: statusCode,
                isExplicitChallenge: isExplicit
            )
        }
        lock.unlock()
    }

    func register(
        taskID: Int,
        followRedirects: Bool,
        encodingName: String?,
        continuation: CheckedContinuation<HTTPBridgeResponse, Error>
    ) {
        lock.lock()
        tasks[taskID] = TaskState(
            followRedirects: followRedirects,
            encodingName: encodingName,
            continuation: continuation
        )
        lock.unlock()
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        lock.lock()
        let follow = tasks[task.taskIdentifier]?.followRedirects ?? true
        lock.unlock()

        guard follow else {
            completionHandler(nil)
            return
        }

        guard let nextURL = request.url else {
            lock.lock()
            tasks[task.taskIdentifier]?.overrideError = RuntimeError.networkBlocked(reason: "Redirect URL is missing.")
            lock.unlock()
            task.cancel()
            completionHandler(nil)
            return
        }

        do {
            try validator.validate(nextURL)
            completionHandler(request)
        } catch {
            lock.lock()
            tasks[task.taskIdentifier]?.overrideError = error
            lock.unlock()
            task.cancel()
            completionHandler(nil)
        }
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        if response.expectedContentLength > Int64(maxResponseBytes) {
            lock.lock()
            tasks[dataTask.taskIdentifier]?.overrideError = RuntimeError.resourceLimitExceeded(
                "HTTP response exceeds maximum allowed size of \(maxResponseBytes) bytes."
            )
            lock.unlock()
            completionHandler(.cancel)
            return
        }

        lock.lock()
        tasks[dataTask.taskIdentifier]?.response = response as? HTTPURLResponse
        lock.unlock()
        completionHandler(.allow)
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive data: Data
    ) {
        var exceeded = false
        lock.lock()
        if var state = tasks[dataTask.taskIdentifier] {
            if state.buffer.count + data.count > maxResponseBytes {
                state.overrideError = RuntimeError.resourceLimitExceeded(
                    "HTTP response exceeds maximum allowed size of \(maxResponseBytes) bytes."
                )
                tasks[dataTask.taskIdentifier] = state
                exceeded = true
            } else {
                state.buffer.append(data)
                tasks[dataTask.taskIdentifier] = state
            }
        }
        lock.unlock()

        if exceeded {
            dataTask.cancel()
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        lock.lock()
        guard let state = tasks.removeValue(forKey: task.taskIdentifier) else {
            lock.unlock()
            return
        }
        lock.unlock()

        if let overrideError = state.overrideError {
            state.continuation.resume(throwing: overrideError)
            return
        }

        if let error {
            state.continuation.resume(throwing: error)
            return
        }

        guard let httpResponse = state.response else {
            state.continuation.resume(throwing: RuntimeError.networkBlocked(reason: "Response was not a valid HTTP response."))
            return
        }

        var normalizedHeaders: [String: String] = [:]
        for (key, value) in httpResponse.allHeaderFields {
            normalizedHeaders[String(describing: key)] = String(describing: value)
        }
        if let responseURL = httpResponse.url {
            let cookies = HTTPCookie.cookies(withResponseHeaderFields: normalizedHeaders, for: responseURL)
            for cookie in cookies {
                cookieStorage.setCookie(cookie)
            }
        }

        let bodyEncoding = state.encodingName ?? httpResponse.textEncodingName
        let body = HTTPBridge.decodeBody(state.buffer, encodingName: bodyEncoding)
        let finalURL = httpResponse.url?.absoluteString ?? task.originalRequest?.url?.absoluteString ?? ""

        if httpResponse.statusCode == 403 || httpResponse.statusCode == 503,
           let challengedURL = httpResponse.url ?? task.originalRequest?.url {
            recordChallengeIfNeeded(
                statusCode: httpResponse.statusCode,
                url: challengedURL,
                headers: normalizedHeaders,
                body: body
            )
        }

        state.continuation.resume(
            returning: HTTPBridgeResponse(
                status: httpResponse.statusCode,
                headers: normalizedHeaders,
                body: body,
                finalUrl: finalURL
            )
        )
    }

    private static func isExplicitChallenge(headers: [String: String], bodyPreview: String) -> Bool {
        for (key, value) in headers {
            if key.lowercased() == "cf-mitigated", value.lowercased().contains("challenge") {
                return true
            }
            if key.lowercased() == "server", value.lowercased().contains("ddos-guard") {
                return true
            }
        }
        let lower = bodyPreview.lowercased()
        let markers = [
            "just a moment...",
            "cf-browser-verification",
            "challenge-platform",
            "__cf_chl_opt",
            "checking your browser before accessing",
            "ddos-guard"
        ]
        return markers.contains { lower.contains($0) }
    }
}
