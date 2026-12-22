import ShioriCore
import ShioriSync
import SwiftUI

/// Per-manga Tracking sheet allowing search/bind, status/progress/score edits, and conflict resolution.
struct TrackingSheetView: View {
    @State private var viewModel: TrackingSheetViewModel
    @Environment(\.dismiss) private var dismiss

    init(
        mangaID: Int64,
        mangaTitle: String,
        trackerRepository: any TrackerRepository,
        coordinator: TrackerSyncCoordinator
    ) {
        _viewModel = State(
            initialValue: TrackingSheetViewModel(
                mangaID: mangaID,
                mangaTitle: mangaTitle,
                trackerRepository: trackerRepository,
                coordinator: coordinator
            )
        )
    }

    var body: some View {
        NavigationStack {
            List {
                if viewModel.accounts.isEmpty {
                    ContentUnavailableView(
                        "No Trackers Connected",
                        systemImage: "arrow.triangle.2.circlepath",
                        description: Text("Connect a tracker (AniList, MyAnimeList, Kitsu, or MangaUpdates) in More → Tracking first.")
                    )
                } else {
                    ForEach(viewModel.accounts) { account in
                        Section(account.serviceID.displayName) {
                            if let binding = viewModel.binding(for: account.serviceID) {
                                boundRow(binding)
                            } else {
                                Button("Search & Bind") {
                                    Task { await viewModel.search(service: account.serviceID) }
                                }
                            }
                        }
                    }

                    if viewModel.activeSearchService != nil {
                        Section("Search Results") {
                            HStack {
                                TextField("Search title", text: $viewModel.searchQuery)
                                Button("Go") {
                                    if let service = viewModel.activeSearchService {
                                        Task { await viewModel.search(service: service) }
                                    }
                                }
                            }
                            ForEach(viewModel.searchResults) { result in
                                Button {
                                    Task { await viewModel.bind(result) }
                                } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(result.title).font(.body)
                                        if let chapters = result.totalChapters {
                                            Text("\(chapters) chapters")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                                .foregroundStyle(.primary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Tracking")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task { await viewModel.load() }
            .alert(
                "Progress Conflict",
                isPresented: Binding(
                    get: { viewModel.pendingConflict != nil },
                    set: { if !$0 { viewModel.pendingConflict = nil } }
                )
            ) {
                Button("Keep Local") { Task { await viewModel.resolveConflict(useRemote: false) } }
                Button("Use Remote") { Task { await viewModel.resolveConflict(useRemote: true) } }
                Button("Cancel", role: .cancel) {}
            } message: {
                if let conflict = viewModel.pendingConflict {
                    Text("Local chapter \(Int(conflict.binding.lastChapterRead)) vs remote chapter \(Int(conflict.remote.lastChapterRead)).")
                }
            }
        }
    }

    private func boundRow(_ binding: TrackerBinding) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(binding.remoteTitle)
                    .font(.headline)
                Spacer()
                syncBadge(binding.syncState)
            }

            Picker(
                "Status",
                selection: Binding(
                    get: { binding.status },
                    set: { next in
                        var copy = binding
                        copy.status = next
                        Task { await viewModel.update(copy) }
                    }
                )
            ) {
                ForEach(TrackerStatus.allCases) { st in
                    Text(st.displayName).tag(st)
                }
            }

            Stepper(
                "Chapter \(Int(binding.lastChapterRead))\(binding.totalChapters.map { " / \($0)" } ?? "")",
                value: Binding(
                    get: { binding.lastChapterRead },
                    set: { next in
                        var copy = binding
                        copy.lastChapterRead = max(0, next)
                        Task { await viewModel.update(copy) }
                    }
                ),
                in: 0...9999,
                step: 1
            )

            Stepper(
                "Score \(String(format: "%.1f", binding.score)) / 10",
                value: Binding(
                    get: { binding.score },
                    set: { next in
                        var copy = binding
                        copy.score = min(10.0, max(0.0, (next * 2.0).rounded() / 2.0))
                        Task { await viewModel.update(copy) }
                    }
                ),
                in: 0...10,
                step: 0.5
            )

            HStack {
                Button("Pull Sync") {
                    Task { await viewModel.pullSync(binding) }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer()

                Button("Unbind", role: .destructive) {
                    Task { await viewModel.unbind(binding) }
                }
                .font(.caption)
            }
        }
    }

    @ViewBuilder
    private func syncBadge(_ state: TrackerSyncState) -> some View {
        switch state {
        case .synced:
            Label("Synced", systemImage: "checkmark.circle.fill")
                .font(.caption2)
                .foregroundStyle(.green)
        case .pendingPush:
            Label("Pending", systemImage: "clock.fill")
                .font(.caption2)
                .foregroundStyle(.orange)
        case .error:
            Label("Error", systemImage: "exclamationmark.triangle.fill")
                .font(.caption2)
                .foregroundStyle(.red)
        }
    }
}
