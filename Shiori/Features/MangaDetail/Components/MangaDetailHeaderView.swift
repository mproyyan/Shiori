import ShioriCore
import ShioriUI
import SwiftUI

/// Header section showing cover, title, author/artist, status, synopsis, genres, and primary actions.
struct MangaDetailHeaderView: View {
    let manga: Manga
    let primaryCTATitle: String
    let isCTAEnabled: Bool
    let isSynopsisExpanded: Bool
    let assignedCategoryCount: Int
    let onCoverTap: () -> Void
    let onPrimaryCTA: () -> Void
    let onToggleFavorite: () -> Void
    let onOpenCategories: () -> Void
    let onToggleSynopsis: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
            HStack(alignment: .top, spacing: DesignTokens.Spacing.medium) {
                Button(action: onCoverTap) {
                    CoverImageView(urlString: manga.thumbnailURL, title: manga.title)
                        .frame(width: 112)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Shows full-screen cover preview")

                VStack(alignment: .leading, spacing: DesignTokens.Spacing.xSmall) {
                    Text(manga.title)
                        .font(.title3)
                        .bold()

                    if let author = manga.author, !author.isEmpty {
                        Label(author, systemImage: "person")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    if let artist = manga.artist, !artist.isEmpty, artist != manga.author {
                        Label(artist, systemImage: "paintbrush")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    Label(statusLabel(manga.status), systemImage: statusSymbol(manga.status))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }

            Button(primaryCTATitle, systemImage: "book.pages", action: onPrimaryCTA)
                .buttonStyle(.borderedProminent)
                .frame(maxWidth: .infinity, minHeight: DesignTokens.Layout.minimumTapTarget)
                .disabled(!isCTAEnabled)

            HStack(spacing: DesignTokens.Spacing.small) {
                Button(
                    manga.isFavorite ? "In Library" : "Add to Library",
                    systemImage: manga.isFavorite ? "heart.fill" : "heart",
                    action: onToggleFavorite
                )
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity, minHeight: DesignTokens.Layout.minimumTapTarget)

                Button(
                    assignedCategoryCount > 0 ? "Categories (\(assignedCategoryCount))" : "Categories",
                    systemImage: "folder",
                    action: onOpenCategories
                )
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity, minHeight: DesignTokens.Layout.minimumTapTarget)
            }

            if let description = manga.description, !description.isEmpty {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.xSmall) {
                    Text(description)
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .lineLimit(isSynopsisExpanded ? nil : 3)

                    Button(isSynopsisExpanded ? "Show Less" : "Read More", action: onToggleSynopsis)
                        .font(.subheadline)
                }
            }

            if !manga.genres.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: DesignTokens.Spacing.small) {
                        ForEach(manga.genres, id: \.self) { genre in
                            Text(genre)
                                .font(.caption)
                                .padding(.horizontal, DesignTokens.Spacing.small)
                                .padding(.vertical, 4)
                                .background(.quaternary, in: .capsule)
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
        .padding(.vertical, DesignTokens.Spacing.small)
    }

    private func statusLabel(_ status: MangaStatus) -> String {
        switch status {
        case .unknown: String(localized: "Unknown")
        case .ongoing: String(localized: "Ongoing")
        case .completed: String(localized: "Completed")
        case .licensed: String(localized: "Licensed")
        case .publishingFinished: String(localized: "Publishing Finished")
        case .cancelled: String(localized: "Cancelled")
        case .onHiatus: String(localized: "On Hiatus")
        }
    }

    private func statusSymbol(_ status: MangaStatus) -> String {
        switch status {
        case .ongoing: "clock"
        case .completed, .publishingFinished: "checkmark.circle"
        case .onHiatus: "pause.circle"
        case .cancelled: "xmark.circle"
        case .licensed: "lock"
        case .unknown: "questionmark.circle"
        }
    }
}
