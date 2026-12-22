import ShioriCore
import ShioriSync
import SwiftUI

/// Updates tab showing newly fetched chapters grouped by day with foreground Smart Library Update controls.
struct UpdatesView: View {
    @State private var viewModel: UpdatesViewModel
    let onSelectManga: (Int64) -> Void
    let onOpenChapter: (Int64, Int64) -> Void

    init(
        trackerRepository: any TrackerRepository,
        chapterRepository: any ChapterRepository,
        libraryUpdater: LibraryUpdater?,
        settingsStore: any AppSettingsStore,
        onSelectManga: @escaping (Int64) -> Void,
        onOpenChapter: @escaping (Int64, Int64) -> Void
    ) {
        _viewModel = State(
            initialValue: UpdatesViewModel(
                trackerRepository: trackerRepository,
                chapterRepository: chapterRepository,
                libraryUpdater: libraryUpdater,
                settingsStore: settingsStore
            )
        )
        self.onSelectManga = onSelectManga
        self.onOpenChapter = onOpenChapter
    }

    var body: some View {
        List {
            if viewModel.isUpdating {
                Section {
                    HStack(spacing: 12) {
                        ProgressView()
                        VStack(alignment: .leading, spacing: 2) {
                            if let progress = viewModel.progress {
                                Text("Updating \(progress.completed) / \(progress.total)…")
                                    .font(.subheadline.weight(.medium))
                                Text(progress.currentTitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            } else {
                                Text("Checking library for updates…")
                                    .font(.subheadline)
                            }
                        }
                        Spacer()
                        Button("Cancel") { viewModel.cancelUpdate() }
                            .font(.caption.bold())
                    }
                }
            } else if let banner = viewModel.statusBanner {
                Section {
                    HStack {
                        Text(banner)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Dismiss") { viewModel.statusBanner = nil }
                            .font(.caption2)
                    }
                }
            }

            if viewModel.sections.isEmpty {
                ContentUnavailableView(
                    "No Recent Updates",
                    systemImage: "clock.arrow.circlepath",
                    description: Text("Pull to refresh to check your ongoing library manga for new chapters.")
                )
                .listRowBackground(Color.clear)
            } else {
                ForEach(viewModel.sections) { section in
                    Section(section.title) {
                        ForEach(section.entries) { entry in
                            updateRow(entry)
                        }
                    }
                }
            }
        }
        .navigationTitle("Updates")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    Task { await viewModel.runSmartUpdate() }
                } label: {
                    Label("Update Library", systemImage: "arrow.clockwise")
                }
                .disabled(viewModel.isUpdating)
                .accessibilityIdentifier("updates-refresh-button")
            }
        }
        .refreshable {
            await viewModel.runSmartUpdate()
        }
        .task {
            viewModel.startObserving()
        }
        .onDisappear {
            viewModel.stopObserving()
        }
    }

    private func updateRow(_ entry: UpdateEntry) -> some View {
        HStack(spacing: 12) {
            Button {
                onSelectManga(entry.mangaID)
            } label: {
                CoverImageView(urlString: entry.mangaThumbnailURL, title: entry.mangaTitle)
                    .frame(width: 42)
            }
            .buttonStyle(.plain)

            Button {
                onOpenChapter(entry.mangaID, entry.chapterID)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.mangaTitle)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(entry.isRead ? .secondary : .primary)
                        .lineLimit(1)
                    Text(entry.chapterName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
            }
            .buttonStyle(.plain)

            Button {
                Task { await viewModel.toggleRead(entry) }
            } label: {
                Image(systemName: entry.isRead ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(entry.isRead ? Color.accentColor : .secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(entry.isRead ? "Mark Unread" : "Mark Read")
        }
    }
}
