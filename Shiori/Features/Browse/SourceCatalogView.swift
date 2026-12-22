import ShioriCore
import ShioriExtensions
import SwiftUI

/// Single-source catalog view with Popular/Latest/Search feeds, infinite pagination, and dynamic filters.
struct SourceCatalogView: View {
    @State private var viewModel: SourceCatalogViewModel
    private let cookieStore: SourceCookieStore
    let onSelectManga: (Int64) -> Void

    init(
        sourceID: String,
        sourceRepository: any SourceRepository,
        mangaRepository: any MangaRepository,
        clientRegistry: SourceClientRegistry,
        cookieStore: SourceCookieStore,
        onSelectManga: @escaping (Int64) -> Void
    ) {
        _viewModel = State(
            initialValue: SourceCatalogViewModel(
                sourceID: sourceID,
                sourceRepository: sourceRepository,
                mangaRepository: mangaRepository,
                clientRegistry: clientRegistry
            )
        )
        self.cookieStore = cookieStore
        self.onSelectManga = onSelectManga
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Feed", selection: Binding(
                get: { viewModel.mode },
                set: { next in Task { await viewModel.switchMode(next) } }
            )) {
                ForEach(viewModel.availableModes) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.vertical, 8)

            content
        }
        .navigationTitle(viewModel.source?.name ?? viewModel.sourceID)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $viewModel.searchText, prompt: "Search source")
        .onSubmit(of: .search) {
            Task { await viewModel.submitSearch() }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if !viewModel.filterDefinitions.isEmpty {
                    Button {
                        viewModel.isShowingFilterSheet = true
                    } label: {
                        Label("Filters", systemImage: "line.3.horizontal.decrease.circle")
                    }
                }
                Button {
                    viewModel.isGridMode.toggle()
                } label: {
                    Label(
                        viewModel.isGridMode ? "List" : "Grid",
                        systemImage: viewModel.isGridMode ? "list.bullet" : "square.grid.2x2"
                    )
                }
            }
        }
        .sheet(isPresented: $viewModel.isShowingFilterSheet) {
            DynamicFilterSheet(
                definitions: viewModel.filterDefinitions,
                initialValues: viewModel.filterValues
            ) { values in
                Task { await viewModel.applyFilters(values) }
            }
        }
        .sheet(isPresented: Binding(
            get: { viewModel.challengeURL != nil },
            set: { if !$0 { viewModel.challengeURL = nil } }
        )) {
            if let url = viewModel.challengeURL {
                ChallengeWebViewSheet(
                    sourceID: viewModel.sourceID,
                    initialURL: url,
                    cookieStore: cookieStore
                ) {
                    viewModel.challengeURL = nil
                    Task { await viewModel.retryFailedPage() }
                }
            }
        }
        .task {
            await viewModel.loadInitial()
        }
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.paginationState {
        case .loadingFirstPage where viewModel.entries.isEmpty:
            Spacer()
            ProgressView("Loading catalog…")
            Spacer()
        case .failed(let error, 1) where viewModel.entries.isEmpty:
            errorState(error)
        default:
            if viewModel.entries.isEmpty && viewModel.paginationState == .idle {
                ContentUnavailableView(
                    "Search \(viewModel.source?.name ?? "Source")",
                    systemImage: "magnifyingglass",
                    description: Text("Enter a title or apply filters to search this source.")
                )
            } else if viewModel.entries.isEmpty {
                ContentUnavailableView(
                    "No Results",
                    systemImage: "books.vertical",
                    description: Text("No manga matched this feed or query.")
                )
            } else if viewModel.isGridMode {
                gridFeed
            } else {
                listFeed
            }
        }
    }

    private var gridFeed: some View {
        let columns = [GridItem(.adaptive(minimum: 110), spacing: 12, alignment: .top)]
        return ScrollView {
            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(Array(viewModel.entries.enumerated()), id: \.element.url) { idx, item in
                    Button {
                        openManga(item)
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            ZStack(alignment: .topTrailing) {
                                CoverImageView(
                                    urlString: item.thumbnailURL,
                                    title: item.title,
                                    headers: viewModel.coverHeaders
                                )
                                if viewModel.isInLibrary(item) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(.white, Color.accentColor)
                                        .padding(6)
                                }
                            }
                            Text(item.title)
                                .font(.caption.weight(.medium))
                                .lineLimit(2, reservesSpace: true)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .foregroundStyle(.primary)
                        }
                    }
                    .buttonStyle(.plain)
                    .onAppear {
                        Task { await viewModel.loadNextPageIfNeeded(currentIndex: idx) }
                    }
                }
            }
            .padding()

            paginationFooter
        }
        .refreshable {
            await viewModel.reloadFirstPage()
        }
    }

    private var listFeed: some View {
        List {
            ForEach(Array(viewModel.entries.enumerated()), id: \.element.url) { idx, item in
                Button {
                    openManga(item)
                } label: {
                    HStack(spacing: 12) {
                        CoverImageView(
                            urlString: item.thumbnailURL,
                            title: item.title,
                            headers: viewModel.coverHeaders
                        )
                        .frame(width: 48)
                        Text(item.title)
                            .font(.body.weight(.medium))
                            .lineLimit(2)
                            .foregroundStyle(.primary)
                        Spacer()
                        if viewModel.isInLibrary(item) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                }
                .onAppear {
                    Task { await viewModel.loadNextPageIfNeeded(currentIndex: idx) }
                }
            }

            paginationFooter
                .listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .refreshable {
            await viewModel.reloadFirstPage()
        }
    }

    @ViewBuilder
    private var paginationFooter: some View {
        switch viewModel.paginationState {
        case .loadingNextPage:
            HStack {
                Spacer()
                ProgressView()
                Spacer()
            }
            .padding()
        case .loaded(let hasNextPage) where !hasNextPage:
            Text("End of results")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding()
        case .failed(let error, let failedPage):
            VStack(spacing: 6) {
                Text(error.localizedDescription)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Retry Page \(failedPage)") {
                    Task { await viewModel.retryFailedPage() }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .frame(maxWidth: .infinity)
            .padding()
        default:
            EmptyView()
        }
    }

    private func errorState(_ error: SourceError) -> some View {
        ContentUnavailableView {
            Label("Unable to Load Catalog", systemImage: "exclamationmark.triangle")
        } description: {
            Text(error.localizedDescription)
        } actions: {
            Button("Retry") {
                Task { await viewModel.retryFailedPage() }
            }
            .buttonStyle(.borderedProminent)

            if case .challengeRequired(let url) = error {
                Button("Verify in WebView") {
                    viewModel.challengeURL = url ?? viewModel.source?.baseURL.flatMap(URL.init(string:))
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private func openManga(_ dto: RemoteMangaDTO) {
        Task {
            if let mangaID = await viewModel.selectManga(dto) {
                onSelectManga(mangaID)
            }
        }
    }
}
