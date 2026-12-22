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

    @ViewBuilder
    private func rowContent(for source: MangaSource) -> some View {
        let state = viewModel.rowStates[source.id]
        switch state {
        case .loading:
            HStack {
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
                            Task {
                                if let mangaID = await viewModel.selectManga(sourceID: source.id, dto: item) {
                                    onSelectManga(mangaID)
                                }
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                CoverImageView(urlString: item.thumbnailURL, title: item.title, headers: headers)
                                    .frame(width: 96)
                                Text(item.title)
                                    .font(.caption)
                                    .lineLimit(2, reservesSpace: true)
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
}
