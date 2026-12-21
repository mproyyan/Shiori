import ShioriCore
import SwiftUI

/// Filter and sort options sheet for the Library screen.
struct LibraryFilterSheet: View {
    @Bindable var viewModel: LibraryViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Filter") {
                    filterToggle("Unread", option: .unread, systemImage: "circle.fill")
                    filterToggle("Started", option: .started, systemImage: "book")
                    filterToggle("Completed", option: .completed, systemImage: "checkmark.circle")
                    filterToggle("Has Bookmarks", option: .hasBookmarks, systemImage: "bookmark.fill")
                }

                Section("Sort") {
                    Picker("Sort By", selection: Binding(
                        get: { viewModel.sortOption },
                        set: { viewModel.setSort(option: $0, direction: viewModel.sortDirection) }
                    )) {
                        Text("Alphabetical").tag(LibrarySortOption.alphabetical)
                        Text("Last Read").tag(LibrarySortOption.lastRead)
                        Text("Date Added").tag(LibrarySortOption.dateAdded)
                        Text("Unread Count").tag(LibrarySortOption.unreadCount)
                        Text("Total Chapters").tag(LibrarySortOption.totalChapters)
                    }

                    Picker("Direction", selection: Binding(
                        get: { viewModel.sortDirection },
                        set: { viewModel.setSort(option: viewModel.sortOption, direction: $0) }
                    )) {
                        Text("Ascending").tag(SortDirection.ascending)
                        Text("Descending").tag(SortDirection.descending)
                    }
                    .pickerStyle(.segmented)
                }

                Section("Search Scope") {
                    Toggle("Search across all categories", isOn: $viewModel.isSearchingAcrossAllCategories)
                }

                if viewModel.hasActiveFilters {
                    Section {
                        Button("Clear All Filters", role: .destructive, action: viewModel.clearFilters)
                    }
                }
            }
            .navigationTitle("Filter & Sort")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: dismissSheet)
                }
            }
        }
    }

    private func filterToggle(_ title: String, option: LibraryFilterOption, systemImage: String) -> some View {
        Button {
            viewModel.toggleFilter(option)
        } label: {
            HStack {
                Label(title, systemImage: systemImage)
                    .foregroundStyle(.primary)
                Spacer()
                if viewModel.filters.contains(option) {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.tint)
                }
            }
        }
    }

    private func dismissSheet() {
        dismiss()
    }
}
