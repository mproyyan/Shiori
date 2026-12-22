import Foundation

/// Privacy-first diagnostics snapshot exported from the in-app Diagnostics screen.
public struct DiagnosticsSnapshot: Sendable, Codable, Equatable {
    public let generatedAt: Date
    public let appVersion: String
    public let buildNumber: String
    public let osVersion: String
    public let databaseSizeBytes: Int64
    public let coverCacheBytes: Int64
    public let readerCacheBytes: Int64
    public let downloadsBytes: Int64
    public let integrityCheckStatus: String
    public let installedExtensionCount: Int
    public let healthyExtensionCount: Int
    public let degradedExtensionCount: Int
    public let faultedExtensionCount: Int
    public let metricPayloadCount: Int
    public let diagnosticPayloadCount: Int
    public let recentErrorCount: Int
    public let titlesRedacted: Bool
    public let recentErrors: [String]

    public init(
        generatedAt: Date = .now,
        appVersion: String,
        buildNumber: String,
        osVersion: String,
        databaseSizeBytes: Int64,
        coverCacheBytes: Int64,
        readerCacheBytes: Int64,
        downloadsBytes: Int64,
        integrityCheckStatus: String,
        installedExtensionCount: Int,
        healthyExtensionCount: Int,
        degradedExtensionCount: Int,
        faultedExtensionCount: Int,
        metricPayloadCount: Int,
        diagnosticPayloadCount: Int,
        recentErrorCount: Int,
        titlesRedacted: Bool,
        recentErrors: [String]
    ) {
        self.generatedAt = generatedAt
        self.appVersion = appVersion
        self.buildNumber = buildNumber
        self.osVersion = osVersion
        self.databaseSizeBytes = databaseSizeBytes
        self.coverCacheBytes = coverCacheBytes
        self.readerCacheBytes = readerCacheBytes
        self.downloadsBytes = downloadsBytes
        self.integrityCheckStatus = integrityCheckStatus
        self.installedExtensionCount = installedExtensionCount
        self.healthyExtensionCount = healthyExtensionCount
        self.degradedExtensionCount = degradedExtensionCount
        self.faultedExtensionCount = faultedExtensionCount
        self.metricPayloadCount = metricPayloadCount
        self.diagnosticPayloadCount = diagnosticPayloadCount
        self.recentErrorCount = recentErrorCount
        self.titlesRedacted = titlesRedacted
        self.recentErrors = recentErrors
    }
}
