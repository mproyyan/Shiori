import ShioriCore
import ShioriDownloads
import SwiftUI

/// Disk usage screen summarizing downloaded chapters per manga with confirmation-gated cleanup actions.
struct DownloadStorageView: View {
    @State private var viewModel: DownloadStorageViewModel
    @State private var mangaPendingDelete: MangaStorageSummary?
    @State private var isConfirmingDeleteRead = false
    @State private var isConfirmingDeleteAll = false

    init(
        downloadRepository: any DownloadRepository,
        downloadCoordinator: DownloadCoordinator,
        fileStore: DownloadFileStore,
        storageGuard: StorageGuard,
        settingsStore: any AppSettingsStore
    ) {
        _viewModel = State(
            initialValue: DownloadStorageViewModel(
                downloadRepository: downloadRepository,
                downloadCoordinator: downloadCoordinator,
                fileStore: fileStore,
                storageGuard: storageGuard,
                settingsStore: settingsStore
            )
        )
    }

    var body: some View {
        List {
            Section("Summary") {
                LabeledContent(
                    "Downloads Used",
                    value: ByteCountFormatter.string(fromByteCount: viewModel.totalUsedBytes, countStyle: .file)
                )
                if let free = viewModel.freeDeviceBytes {
                    LabeledContent(
                        "Device Free Space",
                        value: ByteCountFormatter.string(fromByteCount: free, countStyle: .file)
                    )
                }
                LabeledContent(
                    "Safety Reserve",
                    value: ByteCountFormatter.string(fromByteCount: viewModel.safetyReserveBytes, countStyle: .file)
                )
            }

            Section("Cleanup") {
                Button("Delete All Read Chapters (\(viewModel.totalReadChapterCount))", role: .destructive) {
                    isConfirmingDeleteRead = true
                }
                .disabled(viewModel.totalReadChapterCount == 0 || viewModel.isWorking)

                Button("Delete All Downloads", role: .destructive) {
                    isConfirmingDeleteAll = true
                }
                .disabled(viewModel.summaries.isEmpty || viewModel.isWorking)
            }

            Section("By Manga") {
                if viewModel.summaries.isEmpty {
                    ContentUnavailableView(
                        "No Downloaded Chapters",
                        systemImage: "internaldrive",
                        description: Text("Downloaded chapters will appear here sorted by storage size.")
                    )
                    .listRowSeparator(.hidden)
                } else {
                    ForEach(viewModel.summaries) { summary in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(summary.title)
                                    .font(.body.weight(.medium))
                                    .lineLimit(1)
                                Text("^[\(summary.downloadedChapterCount) chapter](inflect: true) • \(summary.readDownloadedChapterCount) read")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(ByteCountFormatter.string(fromByteCount: summary.totalBytes, countStyle: .file))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        .swipeActions(edge: .trailing) {
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                mangaPendingDelete = summary
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Download Storage")
        .refreshable {
            await viewModel.refresh()
        }
        .task {
            await viewModel.refresh()
        }
        .confirmationDialog(
            "Delete downloads for \(mangaPendingDelete?.title ?? "")?",
            isPresented: Binding(
                get: { mangaPendingDelete != nil },
                set: { if !$0 { mangaPendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let target = mangaPendingDelete {
                    mangaPendingDelete = nil
                    Task { await viewModel.deleteMangaDownloads(target) }
                }
            }
            Button("Cancel", role: .cancel) { mangaPendingDelete = nil }
        }
        .confirmationDialog(
            "Delete all read downloaded chapters?",
            isPresented: $isConfirmingDeleteRead,
            titleVisibility: .visible
        ) {
            Button("Delete Read Chapters", role: .destructive) {
                Task { await viewModel.deleteAllRead() }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(
            "Delete ALL downloaded chapters?",
            isPresented: $isConfirmingDeleteAll,
            titleVisibility: .visible
        ) {
            Button("Delete All Downloads", role: .destructive) {
                Task { await viewModel.deleteAll() }
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert(
            "Download Storage",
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
}
