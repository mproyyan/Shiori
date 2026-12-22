import Foundation
import ShioriCore

/// Configuration and safety limits applied to `JSRuntimeManager` and its workers.
public struct RuntimeConfiguration: Sendable {
    public var hostVersion: String
    public var supportedAPIVersion: SemanticVersion
    public var defaultTimeoutSeconds: TimeInterval
    public var maxTimeoutSeconds: TimeInterval
    public var maxHTTPRequestsPerCall: Int
    public var maxHTTPResponseBytes: Int
    public var maxHTMLInputBytes: Int
    public var maxActiveDOMDocuments: Int
    public var maxStorageBytes: Int
    public var maxLogEntries: Int
    public var idleEvictionSeconds: TimeInterval
    public var storageDirectory: URL?
    /// When false, disables live DNS lookup in `URLValidator` while still enforcing scheme, hostname, IP literal, and redirect checks.
    public var resolveDNSForSSRF: Bool
    /// Optional factory for customizing `URLSessionConfiguration` (e.g. injecting mock `URLProtocol` in tests).
    public var urlSessionConfigurationFactory: (@Sendable () -> URLSessionConfiguration)?
    /// Optional provider supplying a persistent isolated `HTTPCookieStorage` per `sourceID`.
    public var cookieStorageProvider: (@Sendable (String) -> HTTPCookieStorage)?
    /// Optional provider supplying a verified WebView `User-Agent` per `sourceID` so anti-bot cookies remain valid.
    public var userAgentProvider: (@Sendable (String) -> String?)?
    /// Optional WebKit-backed HTTP transport invoked only when `URLSession` hits a 403/503 challenge
    /// for a source that the user has already verified in WebView (`userAgentProvider?(sourceID) != nil`).
    public var verifiedWebViewTransport: (@Sendable (String, HTTPBridgeRequest) async throws -> HTTPBridgeResponse)?

    public init(
        hostVersion: String = "1.0.0",
        supportedAPIVersion: SemanticVersion = SemanticVersion(major: 1, minor: 0, patch: 0),
        defaultTimeoutSeconds: TimeInterval = 15.0,
        maxTimeoutSeconds: TimeInterval = 30.0,
        maxHTTPRequestsPerCall: Int = 20,
        maxHTTPResponseBytes: Int = 10 * 1024 * 1024,
        maxHTMLInputBytes: Int = 5 * 1024 * 1024,
        maxActiveDOMDocuments: Int = 8,
        maxStorageBytes: Int = 1 * 1024 * 1024,
        maxLogEntries: Int = 500,
        idleEvictionSeconds: TimeInterval = 300.0,
        storageDirectory: URL? = nil,
        resolveDNSForSSRF: Bool = true,
        urlSessionConfigurationFactory: (@Sendable () -> URLSessionConfiguration)? = nil,
        cookieStorageProvider: (@Sendable (String) -> HTTPCookieStorage)? = nil,
        userAgentProvider: (@Sendable (String) -> String?)? = nil,
        verifiedWebViewTransport: (@Sendable (String, HTTPBridgeRequest) async throws -> HTTPBridgeResponse)? = nil
    ) {
        self.hostVersion = hostVersion
        self.supportedAPIVersion = supportedAPIVersion
        self.defaultTimeoutSeconds = defaultTimeoutSeconds
        self.maxTimeoutSeconds = maxTimeoutSeconds
        self.maxHTTPRequestsPerCall = maxHTTPRequestsPerCall
        self.maxHTTPResponseBytes = maxHTTPResponseBytes
        self.maxHTMLInputBytes = maxHTMLInputBytes
        self.maxActiveDOMDocuments = maxActiveDOMDocuments
        self.maxStorageBytes = maxStorageBytes
        self.maxLogEntries = maxLogEntries
        self.idleEvictionSeconds = idleEvictionSeconds
        self.storageDirectory = storageDirectory
        self.resolveDNSForSSRF = resolveDNSForSSRF
        self.urlSessionConfigurationFactory = urlSessionConfigurationFactory
        self.cookieStorageProvider = cookieStorageProvider
        self.userAgentProvider = userAgentProvider
        self.verifiedWebViewTransport = verifiedWebViewTransport
    }
}
