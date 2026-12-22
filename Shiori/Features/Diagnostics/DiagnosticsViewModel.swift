import Foundation
import Observation
import ShioriCore
import ShioriDownloads
import ShioriExtensions
import ShioriPersistence
import ShioriReader

/// ViewModel backing the privacy-first in-app Diagnostics & Maintenance screen.
@MainActor
@Observable
final class DiagnosticsViewModel {
    private(set) var databaseSizeBytes: Int64 = 0
    private(set) var coverCacheBytes: Int64 = 0
    private(set) var readerCacheBytes: Int64 = 0
    private(set) var downloadsBytes: Int64 = 0
    private(set) var integrityStatus = "Not checked"
    private(set) var installedExtensionCount = 0
    private(set) var healthyExtensionCount = 0
    private(set) var degradedExtensionCount = 0
    private(set) var faultedExtensionCount = 0
    private(set) var metricPayloadCount = 0
    private(set) var diagnosticPayloadCount = 0
    private(set) var recentErrorCount = 0
    private(set) var isWorking = false
    var redactTitles = true
    var exportDocument: DiagnosticsJSONDocument?
    var isExporting = false
    var statusMessage: String?
    var errorMessage: String?

    private let databaseMaintenance: DatabaseMaintenance?
    private let installedExtensionRepository: (any InstalledExtensionRepository)?
    private let sourceHealthTracker: SourceHealthTracker
    private let coverCache: CoverCache
    private let pageImagePipeline: PageImagePipeline
    private let downloadFileStore: DownloadFileStore
    private let diagnosticsCollector: DiagnosticsCollector

    init(
        databaseMaintenance: DatabaseMaintenance?,
        installedExtensionRepository: (any InstalledExtensionRepository)?,
        sourceHealthTracker: SourceHealthTracker,
        coverCache: CoverCache,
        pageImagePipeline: PageImagePipeline,
        downloadFileStore: DownloadFileStore,
        diagnosticsCollector: DiagnosticsCollector
    ) {
        self.databaseMaintenance = databaseMaintenance
        self.installedExtensionRepository = installedExtensionRepository
        self.sourceHealthTracker = sourceHealthTracker
        self.coverCache = coverCache
        self.pageImagePipeline = pageImagePipeline
        self.downloadFileStore = downloadFileStore
        self.diagnosticsCollector = diagnosticsCollector
    }

    func refresh() async {
        databaseSizeBytes = databaseMaintenance?.databaseFileSizeBytes() ?? 0
        coverCacheBytes = await coverCache.totalDiskSizeBytes()
        readerCacheBytes = await pageImagePipeline.diskCacheSizeBytes()
        downloadsBytes = downloadFileStore.totalDiskUsageBytes()

        let counts = diagnosticsCollector.payloadCounts()
        metricPayloadCount = counts.metrics
        diagnosticPayloadCount = counts.diagnostics
        recentErrorCount = diagnosticsCollector.recentErrorCount()

        let installed = (try? await installedExtensionRepository?.fetchInstalledExtensions()) ?? []
        let statuses = await sourceHealthTracker.allStatuses()
        installedExtensionCount = installed.count
        var healthy = 0
        var degraded = 0
        var faulted = 0
        for ext in installed {
            switch statuses[ext.id] ?? .unknown {
            case .healthy:
                healthy += 1
            case .degraded, .challengeRequired:
                degraded += 1
            case .unreachable:
                faulted += 1
            case .unknown:
                break
            }
        }
        healthyExtensionCount = healthy
        degradedExtensionCount = degraded
        faultedExtensionCount = faulted
    }

    func runIntegrityCheck() async {
        guard let databaseMaintenance else {
            integrityStatus = "Unavailable"
            return
        }
        isWorking = true
        defer { isWorking = false }
        do {
            let lines = try await databaseMaintenance.runQuickCheck()
            if lines == ["ok"] {
                integrityStatus = "Healthy (ok)"
                statusMessage = "SQLite integrity check passed."
            } else {
                integrityStatus = lines.joined(separator: "; ")
                errorMessage = "Integrity check reported: \(integrityStatus)"
            }
        } catch {
            integrityStatus = "Check failed"
            errorMessage = error.localizedDescription
        }
    }

    func optimizeAndPrune() async {
        guard let databaseMaintenance else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await databaseMaintenance.runOptimize()
            let pruned = try await databaseMaintenance.pruneStalePreviews(olderThanDays: 30)
            await refresh()
            statusMessage = "Database optimized. Pruned \(pruned) stale preview(s)."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func clearImageCaches() async {
        isWorking = true
        defer { isWorking = false }
        await coverCache.clearAll()
        await pageImagePipeline.clearCaches()
        await refresh()
        statusMessage = "Cleared cover and reader image caches."
    }

    func makeSnapshot() -> DiagnosticsSnapshot {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        let osVersion = ProcessInfo.processInfo.operatingSystemVersionString
        let errors = diagnosticsCollector.recentErrors(redactTitles: redactTitles)
        return DiagnosticsSnapshot(
            appVersion: version,
            buildNumber: build,
            osVersion: osVersion,
            databaseSizeBytes: databaseSizeBytes,
            coverCacheBytes: coverCacheBytes,
            readerCacheBytes: readerCacheBytes,
            downloadsBytes: downloadsBytes,
            integrityCheckStatus: integrityStatus,
            installedExtensionCount: installedExtensionCount,
            healthyExtensionCount: healthyExtensionCount,
            degradedExtensionCount: degradedExtensionCount,
            faultedExtensionCount: faultedExtensionCount,
            metricPayloadCount: metricPayloadCount,
            diagnosticPayloadCount: diagnosticPayloadCount,
            recentErrorCount: recentErrorCount,
            titlesRedacted: redactTitles,
            recentErrors: errors
        )
    }

    func prepareExport() {
        do {
            let data = try diagnosticsCollector.exportJSON(snapshot: makeSnapshot())
            exportDocument = DiagnosticsJSONDocument(data: data)
            isExporting = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func clearDiagnosticsLogs() async {
        diagnosticsCollector.clearStoredPayloads()
        await refresh()
        statusMessage = "Cleared local diagnostics logs."
    }

    func dismissError() {
        errorMessage = nil
    }
}
