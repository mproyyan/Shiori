import ShioriCore
import ShioriUI
import SwiftUI

/// Primary library shelf supporting Compact/Comfortable Grid, List, categories, filters, and FTS5 search.
struct LibraryView: View {
    @State private var viewModel: LibraryViewModel
    let onSelectManga: (Int64) -> Void

    init(
        mangaRepository: any MangaRepository,
        categoryRepository: any CategoryRepository,
        settingsStore: any AppSettingsStore,
        importSampleAction: (@Sendable () async throws -> Int)?,
        onSelectManga: @escaping (Int64) -> Void
    ) {
        _viewModel = State(
            initialValue: LibraryViewModel(
                mangaRepository: mangaRepository,
                categoryRepository: categoryRepository,
                settingsStore: settingsStore,
                importSampleAction: importSampleAction
            )
        )
        self.onSelectManga = onSelectManga
    }

    var body: some View {
        VStack(spacing: 0) {
            if !viewModel.categories.isEmpty {
                LibraryCategoryBar(
                    categories: viewModel.categories,
                    selectedCategoryID: viewModel.selectedCategoryID,
                    onSelect: viewModel.selectCategory
                )
            }

            contentView
        }
        .navigationTitle("Library")
        .searchable(text: $viewModel.searchText, prompt: "Search title, author, genre")
        .onChange(of: viewModel.searchText) {
            viewModel.handleSearchTextChanged()
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button("Filter", systemImage: viewModel.hasActiveFilters ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle", action: showFilters)

                Menu("Display Mode", systemImage: "square.grid.2x2") {
                    displayModeButton("Compact Grid", mode: .compactGrid, systemImage: "square.grid.3x2")
                    displayModeButton("Comfortable Grid", mode: .comfortableGrid, systemImage: "square.grid.2x2")
                    displayModeButton("List", mode: .list, systemImage: "list.bullet")
                }
            }
        }
        .sheet(isPresented: $viewModel.isShowingFilterSheet) {
            LibraryFilterSheet(viewModel: viewModel)
        }
        .alert(
            "Library Error",
            isPresented: Binding(
                get: { viewModel.errorMessage != nil },
                set: { if !$0 { viewModel.dismissError() } }
            )
        ) {
            Button("OK", action: viewModel.dismissError)
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
        .task {
            viewModel.startObserving()
        }
        .onDisappear {
            viewModel.stopObserving()
        }
    }

    @ViewBuilder
    private var contentView: some View {
        if viewModel.items.isEmpty {
            if viewModel.isSearchActive {
                ContentUnavailableView.search
            } else if viewModel.selectedCategoryID != nil {
                ContentUnavailableView(
                    "Empty Category",
                    systemImage: "folder",
                    description: Text("No manga are assigned to this category yet.")
                )
            } else {
                ContentUnavailableView {
                    Label("Your library is empty", systemImage: "books.vertical")
                } description: {
                    Text("Import the built-in sample library to explore Shiori before adding local files or extensions.")
                } actions: {
                    Button("Import Sample Library", systemImage: "square.and.arrow.down", action: triggerImport)
                        .buttonStyle(.borderedProminent)
                        .disabled(viewModel.isImporting)
                }
            }
        } else {
            switch viewModel.displayMode {
            case .compactGrid:
                gridContent(isCompact: true)
            case .comfortableGrid:
                gridContent(isCompact: false)
            case .list:
                List(viewModel.items) { manga in
                    Button {
                        onSelectManga(manga.id)
                    } label: {
                        LibraryRowView(manga: manga)
                    }
                    .buttonStyle(.plain)
                }
                .listStyle(.plain)
            }
        }
    }

    private func gridContent(isCompact: Bool) -> some View {
        let minWidth: Double = isCompact ? 105 : 155
        let columns = [GridItem(.adaptive(minimum: minWidth, maximum: isCompact ? 140 : 210), spacing: DesignTokens.Spacing.small)]

        return ScrollView {
            LazyVGrid(columns: columns, spacing: DesignTokens.Spacing.medium) {
                ForEach(viewModel.items) { manga in
                    Button {
                        onSelectManga(manga.id)
                    } label: {
                        LibraryCardView(manga: manga, isCompact: isCompact)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(DesignTokens.Spacing.medium)
        }
    }

    private func displayModeButton(_ title: String, mode: LibraryDisplayMode, systemImage: String) -> some View {
        Button {
            viewModel.setDisplayMode(mode)
        } label: {
            Label(title, systemImage: viewModel.displayMode == mode ? "checkmark" : systemImage)
        }
    }

    private func showFilters() {
        viewModel.isShowingFilterSheet = true
    }

    private func triggerImport() {
        Task {
            await viewModel.importSampleLibrary()
        }
    }
}
