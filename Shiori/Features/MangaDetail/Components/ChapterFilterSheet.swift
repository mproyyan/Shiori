import ShioriCore
import SwiftUI

/// Filter and sort sheet for a manga's chapter list.
struct ChapterFilterSheet: View {
    @Bindable var viewModel: MangaDetailViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Filter") {
                    Toggle("Show Read", isOn: Binding(
                        get: { viewModel.chapterFilter.showRead },
                        set: { value in
                            var updated = viewModel.chapterFilter
                            updated.showRead = value
                            viewModel.updateFilter(updated)
                        }
                    ))
                    Toggle("Show Unread", isOn: Binding(
                        get: { viewModel.chapterFilter.showUnread },
                        set: { value in
                            var updated = viewModel.chapterFilter
                            updated.showUnread = value
                            viewModel.updateFilter(updated)
                        }
                    ))
                    Toggle("Bookmarked Only", isOn: Binding(
                        get: { viewModel.chapterFilter.bookmarkedOnly },
                        set: { value in
                            var updated = viewModel.chapterFilter
                            updated.bookmarkedOnly = value
                            viewModel.updateFilter(updated)
                        }
                    ))
                    Toggle("Downloaded Only", isOn: Binding(
                        get: { viewModel.chapterFilter.downloadedOnly },
                        set: { value in
                            var updated = viewModel.chapterFilter
                            updated.downloadedOnly = value
                            viewModel.updateFilter(updated)
                        }
                    ))
                }

                Section("Sort") {
                    Picker("Sort Order", selection: Binding(
                        get: { viewModel.chapterSort },
                        set: { viewModel.updateSort($0) }
                    )) {
                        Text("Chapter Number (Newest)").tag(ChapterSort.chapterNumberDescending)
                        Text("Chapter Number (Oldest)").tag(ChapterSort.chapterNumberAscending)
                        Text("Source Order (Newest)").tag(ChapterSort.sourceOrderDescending)
                        Text("Source Order (Oldest)").tag(ChapterSort.sourceOrderAscending)
                        Text("Upload Date (Newest)").tag(ChapterSort.uploadDateDescending)
                        Text("Upload Date (Oldest)").tag(ChapterSort.uploadDateAscending)
                    }
                }
            }
            .navigationTitle("Chapters")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: closeSheet)
                }
            }
        }
    }

    private func closeSheet() {
        dismiss()
    }
}
