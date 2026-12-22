import Foundation
import ShioriCore
import ShioriDownloads
import ShioriExtensions
import ShioriPersistence
import ShioriReader
import Testing
@testable import Shiori

@MainActor
@Suite("DiagnosticsCollector & DiagnosticsViewModel")
struct DiagnosticsViewModelTests {
    private struct SampleError: LocalizedError {
        let errorDescription: String?
    }

    @Test("Redacts secrets always, redacts titles on request, and caps ring buffer at 50")
    func collectorRedactionAndRingBufferCap() throws {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "ShioriDiagTest-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: dir) }

        let collector = DiagnosticsCollector(storageDirectory: dir)
        let raw = #"Failed Bearer abc123.def Cookie: sid=xyz access_token=tok999 title="Secret Manga""#
        let unredactedTitles = DiagnosticsCollector.sanitize(raw, redactTitles: false)
        #expect(!unredactedTitles.contains("abc123"))
        #expect(!unredactedTitles.contains("sid=xyz"))
        #expect(!unredactedTitles.contains("tok999"))
        #expect(unredactedTitles.contains("Secret Manga"))

        let redactedTitles = DiagnosticsCollector.sanitize(raw, redactTitles: true)
        #expect(!redactedTitles.contains("Secret Manga"))
        #expect(redactedTitles.contains("[REDACTED]"))

        for i in 1...65 {
            collector.recordNonFatal(SampleError(errorDescription: "Err \(i) Bearer secret-\(i)"))
        }
        #expect(collector.recentErrorCount() == DiagnosticsCollector.maxRecentErrors)
        let latest = collector.recentErrors(redactTitles: true)
        #expect(latest.count == 50)
        #expect(latest.first?.contains("Err 16") == true)
        #expect(latest.last?.contains("secret-65") == false)
    }

    @Test("DiagnosticsViewModel checks integrity, optimizes DB, clears caches, and exports JSON")
    func viewModelWorkflow() async throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appending(path: "ShioriDiagVM-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let db = try DatabaseManager.makeInMemory()
        let maintenance = DatabaseMaintenance(databaseManager: db)
        let collector = DiagnosticsCollector(storageDirectory: tempRoot.appending(path: "diag"))
        collector.recordNonFatal(SampleError(errorDescription: #"Load failed title="Private Title" Bearer supersecret"#))

        let coverCache = CoverCache(diskDirectory: tempRoot.appending(path: "covers"))
        let pipeline = PageImagePipeline(diskCache: DiskLRUCache(directoryURL: tempRoot.appending(path: "reader")))
        let fileStore = DownloadFileStore(rootDirectory: tempRoot.appending(path: "downloads"))
        let healthTracker = SourceHealthTracker()

        let vm = DiagnosticsViewModel(
            databaseMaintenance: maintenance,
            installedExtensionRepository: nil,
            sourceHealthTracker: healthTracker,
            coverCache: coverCache,
            pageImagePipeline: pipeline,
            downloadFileStore: fileStore,
            diagnosticsCollector: collector
        )

        await vm.refresh()
        #expect(vm.recentErrorCount == 1)

        await vm.runIntegrityCheck()
        #expect(vm.integrityStatus == "Healthy (ok)")

        await vm.optimizeAndPrune()
        #expect(vm.statusMessage?.contains("optimized") == true)

        await vm.clearImageCaches()
        #expect(vm.coverCacheBytes == 0)
        #expect(vm.readerCacheBytes == 0)

        vm.redactTitles = true
        let snapshot = vm.makeSnapshot()
        let data = try collector.exportJSON(snapshot: snapshot)
        let jsonString = String(decoding: data, as: UTF8.self)
        #expect(!jsonString.contains("supersecret"))
        #expect(!jsonString.contains("Private Title"))

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(DiagnosticsSnapshot.self, from: data)
        #expect(decoded.integrityCheckStatus == "Healthy (ok)")
        #expect(decoded.titlesRedacted == true)
    }
}
