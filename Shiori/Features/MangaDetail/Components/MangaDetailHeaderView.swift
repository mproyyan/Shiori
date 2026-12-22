import ShioriCore
import ShioriUI
import SwiftUI

/// Header section showing cover, vertically centered metadata, single-row action bar, synopsis, and genres.
struct MangaDetailHeaderView: View {
    let manga: Manga
    let primaryCTATitle: String
    let isCTAEnabled: Bool
    let isSynopsisExpanded: Bool
    let assignedCategoryCount: Int
    let canOpenWebView: Bool
    let onCoverTap: () -> Void
    let onPrimaryCTA: () -> Void
    let onToggleFavorite: () -> Void
    let onOpenCategories: () -> Void
    let onOpenWebView: () -> Void
    let onToggleSynopsis: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
            HStack(alignment: .center, spacing: DesignTokens.Spacing.medium) {
                Button(action: onCoverTap) {
                    CoverImageView(urlString: manga.thumbnailURL, title: manga.title)
                        .frame(width: 132)
                }
                .buttonStyle(.borderless)
                .accessibilityHint("Shows full-screen cover preview")

                VStack(alignment: .leading, spacing: 10) {
                    Text(manga.title)
                        .font(.title2.bold())
                        .lineLimit(3)

                    VStack(alignment: .leading, spacing: 8) {
                        if let author = manga.author, !author.isEmpty {
                            metadataRow(text: author, systemImage: "person")
                        }

                        if let artist = manga.artist, !artist.isEmpty, artist != manga.author {
                            metadataRow(text: artist, systemImage: "paintbrush")
                        }

                        metadataRow(
                            text: statusLabel(manga.status),
                            systemImage: statusSymbol(manga.status)
                        )
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack(spacing: 8) {
                Button(action: onPrimaryCTA) {
                    HStack(spacing: 6) {
                        Image(systemName: "play.fill")
                            .font(.subheadline.weight(.semibold))
                        Text(primaryCTATitle)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(isCTAEnabled ? Color.white : Color.secondary)
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, minHeight: DesignTokens.Layout.minimumTapTarget)
                    .background(
                        isCTAEnabled ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
                }
                .buttonStyle(.borderless)
                .disabled(!isCTAEnabled)
                .accessibilityLabel(primaryCTATitle)

                Button(action: onToggleFavorite) {
                    Image(systemName: manga.isFavorite ? "heart.fill" : "heart")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(manga.isFavorite ? Color.pink : Color.primary)
                        .frame(
                            width: DesignTokens.Layout.minimumTapTarget,
                            height: DesignTokens.Layout.minimumTapTarget
                        )
                        .background(
                            manga.isFavorite ? AnyShapeStyle(Color.pink.opacity(0.18)) : AnyShapeStyle(.quaternary),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(manga.isFavorite ? "In Library" : "Add to Library")
                .accessibilityIdentifier("manga-detail-favorite-button")

                Button(action: onOpenCategories) {
                    Image(systemName: assignedCategoryCount > 0 ? "folder.fill" : "folder")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(assignedCategoryCount > 0 ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                        .frame(
                            width: DesignTokens.Layout.minimumTapTarget,
                            height: DesignTokens.Layout.minimumTapTarget
                        )
                        .background(
                            assignedCategoryCount > 0 ? AnyShapeStyle(.tint.opacity(0.18)) : AnyShapeStyle(.quaternary),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                        .overlay(alignment: .topTrailing) {
                            if assignedCategoryCount > 0 {
                                Text("\(assignedCategoryCount)")
                                    .font(.system(size: 10, weight: .bold))
                                    .monospacedDigit()
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 1)
                                    .background(.tint, in: Capsule())
                                    .offset(x: 4, y: -4)
                            }
                        }
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(
                    assignedCategoryCount > 0 ? "Categories (\(assignedCategoryCount))" : "Categories"
                )
                .accessibilityIdentifier("manga-detail-categories-button")

                Button(action: onOpenWebView) {
                    Image(systemName: "safari")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .opacity(canOpenWebView ? 1.0 : 0.4)
                        .frame(
                            width: DesignTokens.Layout.minimumTapTarget,
                            height: DesignTokens.Layout.minimumTapTarget
                        )
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.borderless)
                .disabled(!canOpenWebView)
                .accessibilityLabel("WebView")
                .accessibilityIdentifier("manga-detail-webview-button")
            }

            if let description = manga.description, !description.isEmpty {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.xSmall) {
                    Text(description)
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .lineLimit(isSynopsisExpanded ? nil : 3)

                    Button(isSynopsisExpanded ? "Show Less" : "Read More", action: onToggleSynopsis)
                        .font(.subheadline)
                        .buttonStyle(.borderless)
                }
            }

            if !manga.genres.isEmpty {
                FlowLayout(
                    horizontalSpacing: DesignTokens.Spacing.small,
                    verticalSpacing: DesignTokens.Spacing.small
                ) {
                    ForEach(manga.genres, id: \.self) { genre in
                        Text(genre)
                            .font(.caption)
                            .lineLimit(1)
                            .padding(.horizontal, DesignTokens.Spacing.small)
                            .padding(.vertical, 4)
                            .background(.quaternary, in: .capsule)
                    }
                }
            }
        }
        .padding(.vertical, DesignTokens.Spacing.small)
    }

    private func metadataRow(text: String, systemImage: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(width: 18, alignment: .center)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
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
