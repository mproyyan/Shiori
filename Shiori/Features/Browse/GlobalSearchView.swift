import ShioriCore
import ShioriExtensions
import SwiftUI

/// Multi-source global search streaming independent horizontal carousels per source.
struct GlobalSearchView: View {
    @State private var viewModel: GlobalSearchViewModel
    @State private var activeChallenge: ChallengeWebViewSheet.Request?
    private let cookieStore: SourceCookieStore?
    let onSelectManga: (Int64) -> Void
    let onOpenSource: (String) -> Void

    init(
        initialQuery: String,
        sourceRepository: any SourceRepository,
        mangaRepository: any MangaRepository,
        clientRegistry: SourceClientRegistry,
        cookieStore: SourceCookieStore? = nil,
        onSelectManga: @escaping (Int64) -> Void,
        onOpenSource: @escaping (String) -> Void
    ) {
        _viewModel = State(
            initialValue: GlobalSearchViewModel(
                initialQuery: initialQuery,
                sourceRepository: sourceRepository,
                mangaRepository: mangaRepository,
                clientRegistry: clientRegistry
            )
        )
        self.cookieStore = cookieStore
        self.onSelectManga = onSelectManga
        self.onOpenSource = onOpenSource
    }

    var body: some View {
        List {
            Section {
                Toggle("Pinned Sources Only", isOn: $viewModel.pinnedOnly)
            }

            if viewModel.targetSources.isEmpty {
                ContentUnavailableView(
                    "No Sources to Search",
                    systemImage: "magnifyingglass",
                    description: Text("Enable at least one extension source (or turn off Pinned Only).")
                )
                .listRowBackground(Color.clear)
            } else {
                ForEach(viewModel.targetSources) { source in
                    Section {
                        rowContent(for: source)
                    } header: {
                        HStack {
                            Text(source.name)
                            Spacer()
                            Button("Open") {
                                onOpenSource(source.id)
                            }
                            .font(.caption.bold())
                            .textCase(nil)
                        }
                    }
                }
            }
        }
        .navigationTitle("Global Search")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $viewModel.query, prompt: "Search all sources")
        .onSubmit(of: .search) {
            viewModel.startSearch()
        }
        .onChange(of: viewModel.pinnedOnly) { _, _ in
            viewModel.handlePinnedOnlyChanged()
        }
        .task {
            await viewModel.loadSources()
        }
        .onDisappear {
            viewModel.cancelSearch()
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
    }

    private func rowContent(for source: MangaSource) -> some View {
        GlobalSearchSourceRowView(
            source: source,
            state: viewModel.rowStates[source.id],
            canVerifyInWebView: cookieStore != nil,
            onSelectEntry: { item in
                Task {
                    if let mangaID = await viewModel.selectManga(sourceID: source.id, dto: item) {
                        onSelectManga(mangaID)
                    }
                }
            },
            onRetry: {
                Task { await viewModel.retry(sourceID: source.id) }
            },
            onVerifyInWebView: { challengeURL in
                activeChallenge = ChallengeWebViewSheet.Request(
                    sourceID: source.id,
                    url: challengeURL
                )
            }
        )
    }
}
