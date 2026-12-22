import ShioriCore
import ShioriExtensions
import ShioriSync
import ShioriUI
import SwiftUI

/// Multi-extension horizontal search screen letting users pick a target source entry to map/migrate onto.
struct MigrateSearchView: View {
    @State private var viewModel: MigrateSearchViewModel
    @State private var activeChallenge: ChallengeWebViewSheet.Request?
    @Environment(\.dismiss) private var dismiss
    private let cookieStore: SourceCookieStore?
    let onOpenMigratedManga: (Int64) -> Void

    init(
        sourceMangaID: Int64,
        mangaRepository: any MangaRepository,
        sourceRepository: any SourceRepository,
        clientRegistry: SourceClientRegistry,
        migrationService: MangaMigrationService,
        cookieStore: SourceCookieStore? = nil,
        onOpenMigratedManga: @escaping (Int64) -> Void
    ) {
        _viewModel = State(
            initialValue: MigrateSearchViewModel(
                sourceMangaID: sourceMangaID,
                mangaRepository: mangaRepository,
                sourceRepository: sourceRepository,
                clientRegistry: clientRegistry,
                migrationService: migrationService
            )
        )
        self.cookieStore = cookieStore
        self.onOpenMigratedManga = onOpenMigratedManga
    }

    var body: some View {
        List {
            if let sourceManga = viewModel.sourceManga {
                Section {
                    HStack(spacing: DesignTokens.Spacing.small) {
                        CoverImageView(urlString: sourceManga.thumbnailURL, title: sourceManga.title)
                            .frame(width: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Migrating")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(sourceManga.title)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(2)
                        }
                        Spacer()
                    }
                    Toggle("Pinned Sources Only", isOn: $viewModel.pinnedOnly)
                }
            }

            if viewModel.targetSources.isEmpty {
                ContentUnavailableView(
                    "No Target Extensions Installed",
                    systemImage: "shippingbox",
                    description: Text("Install and enable at least one Shiori extension in Browse → Extensions before migrating.")
                )
                .listRowBackground(Color.clear)
            } else {
                ForEach(viewModel.targetSources) { source in
                    Section(source.name) {
                        rowContent(for: source)
                    }
                }
            }
        }
        .navigationTitle("Migrate Manga")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $viewModel.query, prompt: "Search target extensions")
        .onSubmit(of: .search) {
            viewModel.startSearch()
        }
        .task {
            await viewModel.loadAndSearch()
        }
        .onDisappear {
            viewModel.cancelSearch()
        }
        .sheet(item: $viewModel.pendingTarget) { target in
            confirmationSheet(for: target)
        }
        .sheet(item: $activeChallenge) { challenge in
            if let cookieStore {
                ChallengeWebViewSheet(
                    sourceID: challenge.sourceID,
                    initialURL: challenge.url,
                    cookieStore: cookieStore
                ) {
                    activeChallenge = nil
                    Task { await viewModel.retry(sourceID: challenge.sourceID) }
                }
            }
        }
        .alert(
            "Migration Complete",
            isPresented: Binding(
                get: { viewModel.completedResult != nil },
                set: { if !$0 { viewModel.completedResult = nil } }
            )
        ) {
            Button("Open Migrated Manga") {
                if let targetID = viewModel.completedResult?.targetMangaID {
                    viewModel.completedResult = nil
                    onOpenMigratedManga(targetID)
                }
            }
            Button("Done", role: .cancel) {
                viewModel.completedResult = nil
                dismiss()
            }
        } message: {
            if let result = viewModel.completedResult {
                Text(
                    "\(result.mode == .migrate ? "Migrated" : "Copied") to \(result.targetTitle).\n" +
                    "Matched chapters: \(result.matchedChaptersCount)\n" +
                    "Categories: \(result.transferredCategoriesCount)\n" +
                    "Trackers: \(result.transferredTrackersCount)"
                )
            }
        }
    }

    @ViewBuilder
    private func rowContent(for source: MangaSource) -> some View {
        let state = viewModel.rowStates[source.id]
        switch state {
        case .loading:
            HStack(spacing: 8) {
                ProgressView()
                Text("Searching…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 8)
        case .results(let entries):
            let headers = source.baseURL.map { ["Referer": $0.hasSuffix("/") ? $0 : "\($0)/"] }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(entries, id: \.url) { item in
                        Button {
                            viewModel.selectTarget(source: source, dto: item)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                CoverImageView(urlString: item.thumbnailURL, title: item.title, headers: headers)
                                    .frame(width: 96)
                                Text(item.title)
                                    .font(.caption)
                                    .lineLimit(2, reservesSpace: true)
                                    .multilineTextAlignment(.leading)
                                    .frame(width: 96, alignment: .leading)
                                    .foregroundStyle(.primary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)
            }
        case .empty:
            Text("No matches")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .failed(let error):
            VStack(alignment: .leading, spacing: 8) {
                Text(error.localizedDescription)
                    .font(.caption)
                    .foregroundStyle(.orange)
                HStack(spacing: 8) {
                    Button("Retry") {
                        Task { await viewModel.retry(sourceID: source.id) }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    if case .challengeRequired(let url) = error,
                       cookieStore != nil,
                       let challengeURL = url ?? source.baseURL.flatMap(URL.init(string:)) {
                        Button("Verify in WebView") {
                            activeChallenge = ChallengeWebViewSheet.Request(
                                sourceID: source.id,
                                url: challengeURL
                            )
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                }
            }
        case nil:
            Text("Enter a search query to begin.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func confirmationSheet(for target: PendingMigrationTarget) -> some View {
        NavigationStack {
            Form {
                if let sourceManga = viewModel.sourceManga {
                    Section("Mapping") {
                        HStack(spacing: 12) {
                            CoverImageView(urlString: sourceManga.thumbnailURL, title: sourceManga.title)
                                .frame(width: 52)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("From")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(sourceManga.title)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(2)
                                Text(sourceManga.sourceID)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        HStack(spacing: 12) {
                            let headers = target.source.baseURL.map { ["Referer": $0.hasSuffix("/") ? $0 : "\($0)/"] }
                            CoverImageView(urlString: target.dto.thumbnailURL, title: target.dto.title, headers: headers)
                                .frame(width: 52)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("To")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(target.dto.title)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(2)
                                Text(target.source.name)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section {
                    Toggle("Transfer Read Progress & Bookmarks", isOn: $viewModel.options.transferChapters)
                    Toggle("Transfer Categories", isOn: $viewModel.options.transferCategories)
                    Toggle("Transfer Tracking Bindings", isOn: $viewModel.options.transferTrackers)
                    Toggle("Transfer Reading Mode & Settings", isOn: $viewModel.options.transferSettings)
                    Toggle("Delete Old Downloads", isOn: $viewModel.options.deleteOldDownloads)
                } header: {
                    Text("Data to Transfer")
                } footer: {
                    Text("Downloaded chapters belong to the old source format and cannot move directly. Enable Delete Old Downloads to free disk space after migrating.")
                }

                if let error = viewModel.migrationErrorMessage {
                    Section {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }

                Section {
                    Button {
                        Task { await viewModel.confirmMigration(mode: .migrate) }
                    } label: {
                        HStack {
                            Spacer()
                            if viewModel.isMigrating {
                                ProgressView()
                            } else {
                                Text("Migrate (Replace Old Entry)")
                                    .fontWeight(.semibold)
                            }
                            Spacer()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(viewModel.isMigrating)
                    .accessibilityIdentifier("confirm-migrate-button")

                    Button {
                        Task { await viewModel.confirmMigration(mode: .copy) }
                    } label: {
                        HStack {
                            Spacer()
                            Text("Copy (Keep Both)")
                            Spacer()
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(viewModel.isMigrating)
                    .accessibilityIdentifier("confirm-copy-button")
                }
            }
            .navigationTitle("Confirm Migration")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        viewModel.cancelConfirmation()
                    }
                    .disabled(viewModel.isMigrating)
                }
            }
        }
        .interactiveDismissDisabled(viewModel.isMigrating)
    }
}
