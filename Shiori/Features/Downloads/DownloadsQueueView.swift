import ShioriCore
import ShioriDownloads
import SwiftUI

/// Persistent Download Queue screen with live progress, drag-to-reorder, retry, and settings controls.
struct DownloadsQueueView: View {
    @State private var viewModel: DownloadsQueueViewModel
    let onOpenStorage: () -> Void

    init(
        downloadRepository: any DownloadRepository,
        downloadCoordinator: DownloadCoordinator,
        settingsStore: any AppSettingsStore,
        onOpenStorage: @escaping () -> Void
    ) {
        _viewModel = State(
            initialValue: DownloadsQueueViewModel(
                downloadRepository: downloadRepository,
                downloadCoordinator: downloadCoordinator,
                settingsStore: settingsStore
            )
        )
        self.onOpenStorage = onOpenStorage
    }

    var body: some View {
        List {
            if let reason = viewModel.status.pauseReason, viewModel.status.isGloballyPaused {
                Section {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: reason == .insufficientStorage ? "externaldrive.badge.exclamationmark" : "pause.circle.fill")
                            .foregroundStyle(reason == .insufficientStorage ? .red : .orange)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(reason.displayMessage)
                                .font(.footnote)
                            if reason == .insufficientStorage {
                                Button("Manage Storage", action: onOpenStorage)
                                    .font(.footnote.weight(.semibold))
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            if viewModel.items.isEmpty {
                Section {
                    ContentUnavailableView(
                        "No Downloads Queued",
                        systemImage: "arrow.down.circle",
                        description: Text("Queue chapters from a manga's detail page to read them offline.")
                    )
                    .listRowSeparator(.hidden)
                }
            } else {
                Section("Queue (\(viewModel.items.count))") {
                    ForEach(viewModel.items) { item in
                        queueRow(item)
                    }
                    .onMove(perform: viewModel.moveItems)
                }
            }
        }
        .navigationTitle("Downloads")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if viewModel.status.isGloballyPaused {
                    Button("Resume All", systemImage: "play.fill") {
                        Task { await viewModel.resumeAll() }
                    }
                } else {
                    Button("Pause All", systemImage: "pause.fill") {
                        Task { await viewModel.pauseAll() }
                    }
                    .disabled(!viewModel.hasActiveOrQueuedItems)
                }

                Menu("More", systemImage: "ellipsis.circle") {
                    Button("Storage Management", systemImage: "internaldrive", action: onOpenStorage)
                    Button("Download Settings", systemImage: "gearshape") {
                        viewModel.isShowingSettingsSheet = true
                    }
                    Divider()
                    Button("Retry All Failed", systemImage: "arrow.clockwise") {
                        Task { await viewModel.retryAllFailed() }
                    }
                    .disabled(!viewModel.hasFailedItems)
                    Button("Clear Completed", systemImage: "trash") {
                        Task { await viewModel.clearCompleted() }
                    }
                    .disabled(!viewModel.hasCompletedItems)
                }
            }
        }
        .sheet(isPresented: $viewModel.isShowingSettingsSheet) {
            settingsSheet
        }
        .alert(
            "Downloads",
            isPresented: Binding(
                get: { viewModel.errorMessage != nil },
                set: { if !$0 { viewModel.dismissError() } }
            )
        ) {
            Button("OK", action: viewModel.dismissError)
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
        .task { viewModel.startObserving() }
        .onDisappear { viewModel.stopObserving() }
    }

    private func queueRow(_ item: DownloadQueueItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.mangaTitle ?? "Manga")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text(item.chapterName ?? "Chapter \(item.chapterID)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                stateBadge(item)
            }

            if item.state == .downloading || item.state == .paused || item.state == .completed {
                ProgressView(value: item.progress)
                HStack {
                    if item.totalPages > 0 {
                        Text("\(item.downloadedPages) / \(item.totalPages) pages (\(Int((item.progress * 100).rounded()))%)")
                    } else {
                        Text("Preparing…")
                    }
                    Spacer()
                    if item.bytesDownloaded > 0 {
                        Text(ByteCountFormatter.string(fromByteCount: item.bytesDownloaded, countStyle: .file))
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }

            if item.state == .failed, let message = item.lastErrorMessage {
                Text(message)
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 2)
        .swipeActions(edge: .trailing) {
            Button("Cancel", systemImage: "xmark", role: .destructive) {
                Task { await viewModel.cancel(item) }
            }
            if item.state == .failed {
                Button("Retry", systemImage: "arrow.clockwise") {
                    Task { await viewModel.retry(item) }
                }
                .tint(.blue)
            } else if item.state == .paused {
                Button("Resume", systemImage: "play.fill") {
                    Task { await viewModel.resume(item) }
                }
                .tint(.green)
            } else if item.state == .queued || item.state == .downloading || item.state == .fetchingPages {
                Button("Pause", systemImage: "pause.fill") {
                    Task { await viewModel.pause(item) }
                }
                .tint(.orange)
            }
        }
        .contextMenu {
            Button("Move to Top", systemImage: "arrow.up.to.line") {
                Task { await viewModel.moveToTop(item) }
            }
            Button("Move to Bottom", systemImage: "arrow.down.to.line") {
                Task { await viewModel.moveToBottom(item) }
            }
            if item.state == .failed {
                Button("Retry", systemImage: "arrow.clockwise") {
                    Task { await viewModel.retry(item) }
                }
            }
            Button("Cancel", systemImage: "trash", role: .destructive) {
                Task { await viewModel.cancel(item) }
            }
        }
    }

    @ViewBuilder
    private func stateBadge(_ item: DownloadQueueItem) -> some View {
        switch item.state {
        case .queued:
            Label("Queued", systemImage: "clock")
                .font(.caption2)
                .foregroundStyle(.secondary)
        case .fetchingPages:
            Label("Fetching", systemImage: "magnifyingglass")
                .font(.caption2)
                .foregroundStyle(.blue)
        case .downloading:
            Label("Downloading", systemImage: "arrow.down.circle.fill")
                .font(.caption2)
                .foregroundStyle(.tint)
        case .paused:
            Label("Paused", systemImage: "pause.circle.fill")
                .font(.caption2)
                .foregroundStyle(.orange)
        case .failed:
            Label("Failed", systemImage: "exclamationmark.triangle.fill")
                .font(.caption2)
                .foregroundStyle(.red)
        case .completed:
            Label("Completed", systemImage: "checkmark.circle.fill")
                .font(.caption2)
                .foregroundStyle(.green)
        }
    }

    private var settingsSheet: some View {
        NavigationStack {
            Form {
                Section("Concurrency") {
                    Stepper(
                        "Concurrent Chapters: \(viewModel.appSettings.downloadSettings.maxConcurrentChapters)",
                        value: $viewModel.appSettings.downloadSettings.maxConcurrentChapters,
                        in: 1...3
                    )
                    Stepper(
                        "Pages per Chapter: \(viewModel.appSettings.downloadSettings.maxConcurrentPagesPerChapter)",
                        value: $viewModel.appSettings.downloadSettings.maxConcurrentPagesPerChapter,
                        in: 1...6
                    )
                }

                Section("Behavior") {
                    Toggle("Download on Wi-Fi Only", isOn: $viewModel.appSettings.downloadsWiFiOnly)
                    Toggle("Auto-Resume on Launch", isOn: $viewModel.appSettings.downloadSettings.autoResumeOnLaunch)
                    Picker("Auto-Delete After Read", selection: $viewModel.appSettings.downloadSettings.autoDeleteAfterRead) {
                        ForEach(AutoDeleteAfterReadPolicy.allCases) { policy in
                            Text(policy.displayName).tag(policy)
                        }
                    }
                }

                Section("Storage Safety Reserve") {
                    Picker("Pause Below", selection: $viewModel.appSettings.storageSafetyReserveBytes) {
                        Text("250 MB").tag(Int64(250 * 1024 * 1024))
                        Text("500 MB").tag(Int64(500 * 1024 * 1024))
                        Text("1 GB").tag(Int64(1024 * 1024 * 1024))
                        Text("2 GB").tag(Int64(2 * 1024 * 1024 * 1024))
                    }
                }
            }
            .navigationTitle("Download Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        viewModel.saveSettings()
                        viewModel.isShowingSettingsSheet = false
                    }
                }
            }
        }
    }
}
