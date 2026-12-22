import ShioriCore
import ShioriDownloads
import ShioriExtensions
import ShioriPersistence
import ShioriReader
import SwiftUI
import UniformTypeIdentifiers

/// Privacy-first Diagnostics & Maintenance screen showing storage, extension health, and MetricKit counts.
struct DiagnosticsView: View {
    @State private var viewModel: DiagnosticsViewModel

    init(
        databaseMaintenance: DatabaseMaintenance?,
        installedExtensionRepository: (any InstalledExtensionRepository)?,
        sourceHealthTracker: SourceHealthTracker,
        coverCache: CoverCache,
        pageImagePipeline: PageImagePipeline,
        downloadFileStore: DownloadFileStore,
        diagnosticsCollector: DiagnosticsCollector
    ) {
        _viewModel = State(
            initialValue: DiagnosticsViewModel(
                databaseMaintenance: databaseMaintenance,
                installedExtensionRepository: installedExtensionRepository,
                sourceHealthTracker: sourceHealthTracker,
                coverCache: coverCache,
                pageImagePipeline: pageImagePipeline,
                downloadFileStore: downloadFileStore,
                diagnosticsCollector: diagnosticsCollector
            )
        )
    }

    var body: some View {
        List {
            Section("Storage Footprint") {
                LabeledContent("Database", value: formatBytes(viewModel.databaseSizeBytes))
                LabeledContent("Cover Cache", value: formatBytes(viewModel.coverCacheBytes))
                LabeledContent("Reader Cache", value: formatBytes(viewModel.readerCacheBytes))
                LabeledContent("Downloads", value: formatBytes(viewModel.downloadsBytes))
            }

            Section("Database Health") {
                LabeledContent("Integrity Check", value: viewModel.integrityStatus)
                Button("Run Integrity Check", systemImage: "checkmark.shield") {
                    Task { await viewModel.runIntegrityCheck() }
                }
                .disabled(viewModel.isWorking)

                Button("Optimize & Prune Stale Previews", systemImage: "sparkles") {
                    Task { await viewModel.optimizeAndPrune() }
                }
                .disabled(viewModel.isWorking)

                Button("Clear Image Caches", systemImage: "trash", role: .destructive) {
                    Task { await viewModel.clearImageCaches() }
                }
                .disabled(viewModel.isWorking)
            }

            Section("Extensions Health") {
                LabeledContent("Installed", value: "\(viewModel.installedExtensionCount)")
                LabeledContent("Healthy", value: "\(viewModel.healthyExtensionCount)")
                LabeledContent("Degraded / Challenge", value: "\(viewModel.degradedExtensionCount)")
                LabeledContent("Unreachable", value: "\(viewModel.faultedExtensionCount)")
            }

            Section {
                LabeledContent("MetricKit Payloads", value: "\(viewModel.metricPayloadCount)")
                LabeledContent("Crash / Hang Payloads", value: "\(viewModel.diagnosticPayloadCount)")
                LabeledContent("Recent Errors", value: "\(viewModel.recentErrorCount)")

                Toggle("Redact manga titles & history", isOn: $viewModel.redactTitles)

                Button("Export Diagnostics Bundle", systemImage: "square.and.arrow.up") {
                    viewModel.prepareExport()
                }
                .disabled(viewModel.isWorking)

                Button("Clear Local Logs", systemImage: "xmark.bin", role: .destructive) {
                    Task { await viewModel.clearDiagnosticsLogs() }
                }
                .disabled(viewModel.isWorking)
            } header: {
                Text("Local Diagnostics (Privacy-First)")
            } footer: {
                Text("All diagnostics stay on-device via Apple MetricKit and OSLog. Cookies and tracker tokens are always stripped from exports.")
            }
        }
        .navigationTitle("Diagnostics")
        .refreshable {
            await viewModel.refresh()
        }
        .task {
            await viewModel.refresh()
        }
        .fileExporter(
            isPresented: $viewModel.isExporting,
            document: viewModel.exportDocument,
            contentType: .json,
            defaultFilename: "shiori-diagnostics.json"
        ) { result in
            if case .failure(let error) = result {
                viewModel.errorMessage = error.localizedDescription
            }
        }
        .alert(
            "Diagnostics",
            isPresented: Binding(
                get: { viewModel.errorMessage != nil || viewModel.statusMessage != nil },
                set: {
                    if !$0 {
                        viewModel.dismissError()
                        viewModel.statusMessage = nil
                    }
                }
            )
        ) {
            Button("OK") {
                viewModel.dismissError()
                viewModel.statusMessage = nil
            }
        } message: {
            Text(viewModel.errorMessage ?? viewModel.statusMessage ?? "")
        }
    }

    private func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
