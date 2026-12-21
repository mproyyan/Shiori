import ShioriCore
import SwiftUI

/// History tab screen showing recently read chapters grouped by day.
struct HistoryView: View {
    @State private var viewModel: HistoryViewModel
    @State private var isConfirmingClear = false
    let onSelectManga: (Int64) -> Void
    let onResumeChapter: (Int64, Int64) -> Void

    init(
        historyRepository: any HistoryRepository,
        onSelectManga: @escaping (Int64) -> Void,
        onResumeChapter: @escaping (Int64, Int64) -> Void
    ) {
        _viewModel = State(initialValue: HistoryViewModel(historyRepository: historyRepository))
        self.onSelectManga = onSelectManga
        self.onResumeChapter = onResumeChapter
    }

    var body: some View {
        List {
            if viewModel.sections.isEmpty {
                if viewModel.isSearchActive {
                    ContentUnavailableView.search
                } else {
                    ContentUnavailableView(
                        "No reading history yet",
                        systemImage: "clock",
                        description: Text("Chapters you open will appear here grouped by day.")
                    )
                }
            } else {
                ForEach(viewModel.sections) { section in
                    Section(section.title) {
                        ForEach(section.entries) { entry in
                            HistoryRowView(
                                entry: entry,
                                onOpenDetail: { onSelectManga(entry.mangaID) },
                                onResume: { onResumeChapter(entry.mangaID, entry.chapterID) }
                            )
                            .swipeActions {
                                Button("Delete", systemImage: "trash", role: .destructive) {
                                    Task { await viewModel.deleteEntry(entry) }
                                }
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("History")
        .searchable(text: $viewModel.searchText, prompt: "Search history")
        .onChange(of: viewModel.searchText) {
            viewModel.handleSearchTextChanged()
        }
        .toolbar {
            if !viewModel.entries.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Button("Clear History", systemImage: "trash") {
                        isConfirmingClear = true
                    }
                    .confirmationDialog("Clear All History?", isPresented: $isConfirmingClear, titleVisibility: .visible) {
                        Button("Clear History", role: .destructive) {
                            Task { await viewModel.clearAll() }
                        }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("This removes all reading session timestamps. Your library and chapter read states will stay intact.")
                    }
                }
            }
        }
        .alert(
            "History Error",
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
}
