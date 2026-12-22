import Foundation
import OSLog
import ShioriCore

#if canImport(MetricKit) && os(iOS)
import MetricKit
#endif

/// Privacy-first local diagnostics collector backed by Apple-native `MetricKit` and a bounded ring buffer.
final class DiagnosticsCollector: NSObject, CrashReporter, @unchecked Sendable {
    static let maxStoredPayloadFiles = 10
    static let maxStoredBytes: Int64 = 2 * 1024 * 1024
    static let maxRecentErrors = 50

    let storageDirectory: URL
    private let lock = NSLock()
    private var isSubscribed = false
    private var errorRingBuffer: [String] = []
    private var breadcrumbs: [String] = []

    init(storageDirectory: URL? = nil) {
        self.storageDirectory = storageDirectory ?? URL.applicationSupportDirectory
            .appending(path: "Shiori/Diagnostics", directoryHint: .isDirectory)
        super.init()
        Self.prepareDirectory(at: self.storageDirectory)
    }

    func start() {
        let shouldSubscribe: Bool = lock.withLock {
            guard !isSubscribed else { return false }
            isSubscribed = true
            return true
        }
        guard shouldSubscribe else { return }

        #if canImport(MetricKit) && os(iOS)
        MXMetricManager.shared.add(self)
        #endif
        ShioriLog.app.info("DiagnosticsCollector started.")
    }

    func stop() {
        let shouldRemove: Bool = lock.withLock {
            guard isSubscribed else { return false }
            isSubscribed = false
            return true
        }
        guard shouldRemove else { return }

        #if canImport(MetricKit) && os(iOS)
        MXMetricManager.shared.remove(self)
        #endif
    }

    func recordNonFatal(_ error: Error, context: [String: String] = [:]) {
        let contextSummary = context
            .sorted(by: { $0.key < $1.key })
            .map { "\($0.key)=\($0.value)" }
            .joined(separator: " ")
        let raw = contextSummary.isEmpty
            ? error.localizedDescription
            : "\(error.localizedDescription) [\(contextSummary)]"
        let cleaned = Self.sanitize(raw, redactTitles: false)
        lock.withLock {
            errorRingBuffer.append(cleaned)
            if errorRingBuffer.count > Self.maxRecentErrors {
                errorRingBuffer.removeFirst(errorRingBuffer.count - Self.maxRecentErrors)
            }
        }
        ShioriLog.app.error("Non-fatal error: \(cleaned, privacy: .private)")
    }

    func recordBreadcrumb(_ message: String, category: String = "app") {
        let cleaned = "[\(category)] \(Self.sanitize(message, redactTitles: false))"
        lock.withLock {
            breadcrumbs.append(cleaned)
            if breadcrumbs.count > Self.maxRecentErrors {
                breadcrumbs.removeFirst(breadcrumbs.count - Self.maxRecentErrors)
            }
        }
    }

    func recentErrors(redactTitles: Bool) -> [String] {
        let copy = lock.withLock { errorRingBuffer }
        return copy.map { Self.sanitize($0, redactTitles: redactTitles) }
    }

    func recentErrorCount() -> Int {
        lock.withLock { errorRingBuffer.count }
    }

    func payloadCounts() -> (metrics: Int, diagnostics: Int) {
        let files = storedPayloadURLs()
        let metrics = files.filter { $0.lastPathComponent.hasPrefix("metric-") }.count
        let diagnostics = files.filter { $0.lastPathComponent.hasPrefix("diagnostic-") }.count
        return (metrics, diagnostics)
    }

    func clearStoredPayloads() {
        lock.withLock {
            errorRingBuffer.removeAll()
            breadcrumbs.removeAll()
        }
        for url in storedPayloadURLs() {
            try? FileManager.default.removeItem(at: url)
        }
    }

    func exportJSON(snapshot: DiagnosticsSnapshot) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(snapshot)
    }

    /// Always strips sensitive credentials/cookies; optionally redacts quoted manga titles and `title=` values.
    static func sanitize(_ text: String, redactTitles: Bool) -> String {
        var result = text
        let secretPatterns: [(String, String)] = [
            (#"(?i)bearer\s+[a-z0-9\-._~+/]+=*"#, "Bearer [REDACTED]"),
            (#"(?i)(cookie|set-cookie)\s*:\s*[^;\r\n\s]+(?:\s*;\s*[^;\r\n\s]+)*"#, "$1: [REDACTED]"),
            (#"(?i)(access_token|refresh_token|session_token|password|authorization)\s*([=:])\s*"?[^&\s",;]+"?"#, "$1$2[REDACTED]")
        ]
        for (pattern, replacement) in secretPatterns {
            if let regex = try? NSRegularExpression(pattern: pattern) {
                let range = NSRange(result.startIndex..., in: result)
                result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: replacement)
            }
        }

        if redactTitles {
            let titlePatterns: [(String, String)] = [
                (#"(?i)(title\s*[=:]\s*)"?[^&\r\n,;"]+"?"#, "$1[REDACTED]"),
                (#""[^"\r\n]{2,}""#, "\"[REDACTED]\"")
            ]
            for (pattern, replacement) in titlePatterns {
                if let regex = try? NSRegularExpression(pattern: pattern) {
                    let range = NSRange(result.startIndex..., in: result)
                    result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: replacement)
                }
            }
        }
        return result
    }

    private func persistPayloadData(_ data: Data, prefix: String) {
        Self.prepareDirectory(at: storageDirectory)
        let filename = "\(prefix)-\(Int64(Date.now.timeIntervalSince1970 * 1000))-\(UUID().uuidString.prefix(6)).json"
        let fileURL = storageDirectory.appending(path: filename)
        try? data.write(to: fileURL, options: .atomic)
        prunePayloadsIfNeeded()
    }

    private func prunePayloadsIfNeeded() {
        var files = storedPayloadURLs().compactMap { url -> (url: URL, size: Int64, date: Date)? in
            guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]) else {
                return nil
            }
            return (url, Int64(values.fileSize ?? 0), values.contentModificationDate ?? .distantPast)
        }
        .sorted { $0.date < $1.date }

        var totalBytes = files.reduce(Int64(0)) { $0 + $1.size }
        while files.count > Self.maxStoredPayloadFiles || totalBytes > Self.maxStoredBytes {
            let oldest = files.removeFirst()
            try? FileManager.default.removeItem(at: oldest.url)
            totalBytes -= oldest.size
        }
    }

    private func storedPayloadURLs() -> [URL] {
        (try? FileManager.default.contentsOfDirectory(
            at: storageDirectory,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        )) ?? []
    }

    private static func prepareDirectory(at url: URL) {
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var mutableURL = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? mutableURL.setResourceValues(values)
    }
}

#if canImport(MetricKit) && os(iOS)
extension DiagnosticsCollector: MXMetricManagerSubscriber {
    func didReceive(_ payloads: [MXMetricPayload]) {
        for payload in payloads {
            persistPayloadData(payload.jsonRepresentation(), prefix: "metric")
        }
    }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        for payload in payloads {
            persistPayloadData(payload.jsonRepresentation(), prefix: "diagnostic")
        }
    }
}
#endif
