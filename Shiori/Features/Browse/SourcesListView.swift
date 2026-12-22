import ShioriCore
import ShioriExtensions
import SwiftUI

/// Lists enabled online sources grouped by language with inline multi-extension search, pinning, and health badges.
struct SourcesListView: View {
    @State private var viewModel: SourcesListViewModel
    @State private var searchViewModel: GlobalSearchViewModel
    @State private var activeChallenge: ChallengeWebViewSheet.Request?
    private let cookieStore: SourceCookieStore?
    let onSelectSource: (String) -> Void
    let onSelectManga: (Int64) -> Void
    let onOpenExtensions: () -> Void

    init(
        sourceRepository: any SourceRepository,
        mangaRepository: any MangaRepository,
        clientRegistry: SourceClientRegistry,
        cookieStore: SourceCookieStore? = nil,
        onSelectSource: @escaping (String) -> Void,
        onSelectManga: @escaping (Int64) -> Void,
        onOpenExtensions: @escaping () -> Void
    ) {
        _viewModel = State(
            initialValue: SourcesListViewModel(
                sourceRepository: sourceRepository,
                clientRegistry: clientRegistry
            )
        )
        _searchViewModel = State(
            initialValue: GlobalSearchViewModel(
                sourceRepository: sourceRepository,
                mangaRepository: mangaRepository,
                clientRegistry: clientRegistry
            )
        )
        self.cookieStore = cookieStore
        self.onSelectSource = onSelectSource
        self.onSelectManga = onSelectManga
        self.onOpenExtensions = onOpenExtensions
    }

    var body: some View {
        List {
            if searchViewModel.isQueryActive {
                globalSearchContent
            } else {
                sourcesListContent
            }
        }
        .searchable(text: $searchViewModel.query, prompt: "Search all extensions")
        .onSubmit(of: .search) {
            searchViewModel.startSearch()
        }
        .onChange(of: searchViewModel.query) { _, _ in
            searchViewModel.handleQueryChanged()
        }
        .onChange(of: searchViewModel.pinnedOnly) { _, _ in
            searchViewModel.handlePinnedOnlyChanged()
        }
        .onChange(of: viewModel.sources) { _, snapshot in
            searchViewModel.updateSources(snapshot)
        }
        .refreshable {
            await viewModel.refreshHealth()
        }
        .task {
            viewModel.startObserving()
            searchViewModel.updateSources(viewModel.sources)
        }
        .onDisappear {
            viewModel.stopObserving()
            searchViewModel.cancelSearch()
        }
        .sheet(item: $activeChallenge) { challenge in
            if let cookieStore {
                ChallengeWebViewSheet(
                    sourceID: challenge.sourceID,
                    initialURL: challenge.url,
                    cookieStore: cookieStore
                ) {
                    activeChallenge = nil
                    Task { await searchViewModel.retry(sourceID: challenge.sourceID) }
                }
            }
        }
    }

    @ViewBuilder
    private var globalSearchContent: some View {
        Section {
            Toggle("Pinned Sources Only", isOn: $searchViewModel.pinnedOnly)
        }

        if searchViewModel.targetSources.isEmpty {
            ContentUnavailableView(
                "No Sources to Search",
                systemImage: "magnifyingglass",
                description: Text("Enable at least one extension source (or turn off Pinned Only).")
            )
            .listRowBackground(Color.clear)
        } else {
            ForEach(searchViewModel.targetSources) { source in
                Section {
                    GlobalSearchSourceRowView(
                        source: source,
                        state: searchViewModel.rowStates[source.id],
                        canVerifyInWebView: cookieStore != nil,
                        onSelectEntry: { item in
                            Task {
                                if let mangaID = await searchViewModel.selectManga(sourceID: source.id, dto: item) {
                                    onSelectManga(mangaID)
                                }
                            }
                        },
                        onRetry: {
                            Task { await searchViewModel.retry(sourceID: source.id) }
                        },
                        onVerifyInWebView: { challengeURL in
                            activeChallenge = ChallengeWebViewSheet.Request(
                                sourceID: source.id,
                                url: challengeURL
                            )
                        }
                    )
                } header: {
                    HStack {
                        Text(source.name)
                        Spacer()
                        Button("Open") {
                            onSelectSource(source.id)
                        }
                        .font(.caption.bold())
                        .textCase(nil)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var sourcesListContent: some View {
        if viewModel.onlineSources.isEmpty {
            ContentUnavailableView {
                Label("No Sources Enabled", systemImage: "globe")
            } description: {
                Text("Add a repository and install extensions to browse online manga.")
            } actions: {
                Button("Open Extensions", action: onOpenExtensions)
                    .buttonStyle(.borderedProminent)
            }
            .listRowBackground(Color.clear)
        } else {
            if !viewModel.pinnedSources.isEmpty {
                Section("Pinned") {
                    ForEach(viewModel.pinnedSources) { source in
                        sourceRow(source)
                    }
                }
            }

            ForEach(viewModel.groupedByLanguage) { group in
                Section(group.lang.uppercased()) {
                    ForEach(group.sources) { source in
                        sourceRow(source)
                    }
                }
            }
        }
    }

    private func sourceRow(_ source: MangaSource) -> some View {
        Button {
            onSelectSource(source.id)
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(source.name)
                            .font(.body.weight(.medium))
                        healthBadge(viewModel.healthBySourceID[source.id] ?? .unknown)
                    }
                    Text("\(source.lang.uppercased()) · v\(source.versionName)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if source.isNSFW {
                    Text("18+")
                        .font(.caption.bold())
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(.red.opacity(0.15), in: RoundedRectangle(cornerRadius: 4))
                        .foregroundStyle(.red)
                }
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .foregroundStyle(.primary)
        .swipeActions(edge: .leading) {
            Button {
                Task { await viewModel.togglePinned(source) }
            } label: {
                Label(
                    source.isPinned ? "Unpin" : "Pin",
                    systemImage: source.isPinned ? "pin.slash" : "pin"
                )
            }
            .tint(.orange)
        }
    }

    @ViewBuilder
    private func healthBadge(_ status: SourceHealthStatus) -> some View {
        switch status {
        case .unknown:
            EmptyView()
        case .healthy:
            Circle().fill(.green).frame(width: 8, height: 8)
                .accessibilityLabel("Healthy")
        case .degraded:
            Circle().fill(.yellow).frame(width: 8, height: 8)
                .accessibilityLabel("Degraded")
        case .challengeRequired:
            Image(systemName: "shield.lefthalf.filled")
                .font(.caption)
                .foregroundStyle(.orange)
                .accessibilityLabel("Verification Required")
        case .unreachable:
            Image(systemName: "exclamationmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.red)
                .accessibilityLabel("Unreachable")
        }
    }
}
