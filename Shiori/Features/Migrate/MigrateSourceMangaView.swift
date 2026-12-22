import ShioriCore
import ShioriUI
import SwiftUI

/// Lists favorited manga belonging to a source so the user can pick one to migrate.
struct MigrateSourceMangaView: View {
    @State private var viewModel: MigrateSourceMangaViewModel
    let onSelectManga: (Int64) -> Void

    init(
        sourceID: String,
        migrationRepository: any MigrationRepository,
        sourceRepository: any SourceRepository,
        onSelectManga: @escaping (Int64) -> Void
    ) {
        _viewModel = State(
            initialValue: MigrateSourceMangaViewModel(
                sourceID: sourceID,
                migrationRepository: migrationRepository,
                sourceRepository: sourceRepository
            )
        )
        self.onSelectManga = onSelectManga
    }

    var body: some View {
        List {
            if viewModel.isLoaded && viewModel.mangaItems.isEmpty {
                ContentUnavailableView(
                    "All Manga Migrated",
                    systemImage: "checkmark.circle",
                    description: Text("No favorited manga remain on this source.")
                )
                .listRowSeparator(.hidden)
            } else {
                ForEach(viewModel.mangaItems) { item in
                    Button {
                        onSelectManga(item.id)
                    } label: {
                        HStack(spacing: DesignTokens.Spacing.medium) {
                            CoverImageView(urlString: item.thumbnailURL, title: item.title)
                                .frame(width: 48)

                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.title)
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(2)

                                Text("^[\(item.totalChapters) chapter](inflect: true) • \(item.unreadCount) unread")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            Image(systemName: "arrow.right.circle")
                                .foregroundStyle(.tint)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle(viewModel.sourceName)
        .navigationBarTitleDisplayMode(.inline)
        .task { viewModel.startObserving() }
        .onDisappear { viewModel.stopObserving() }
    }
}
