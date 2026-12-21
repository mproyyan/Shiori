import ShioriCore
import ShioriUI
import SwiftUI

/// Stateless chapter row displaying title/number, scanlator, upload date, partial progress, and state icons.
struct ChapterRowView: View {
    let chapter: Chapter

    var body: some View {
        HStack(spacing: DesignTokens.Spacing.small) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: DesignTokens.Spacing.xSmall) {
                    if chapter.isBookmarked {
                        Image(systemName: "bookmark.fill")
                            .font(.caption)
                            .foregroundStyle(.tint)
                            .accessibilityLabel("Bookmarked")
                    }

                    Text(displayTitle)
                        .font(.subheadline)
                        .bold(!chapter.isRead)
                        .foregroundStyle(chapter.isRead ? .secondary : .primary)
                        .lineLimit(1)
                }

                HStack(spacing: DesignTokens.Spacing.small) {
                    if let uploaded = chapter.dateUploaded {
                        Text(uploaded, format: .dateTime.day().month().year())
                    }
                    if let scanlator = chapter.scanlator, !scanlator.isEmpty {
                        Text(scanlator)
                    }
                    if let total = chapter.totalPages, chapter.lastPageRead > 0, !chapter.isRead {
                        Text("p. \(chapter.lastPageRead) / \(total)")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)

            Image(systemName: chapter.isRead ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(chapter.isRead ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
                .accessibilityLabel(chapter.isRead ? "Read" : "Unread")
        }
        .frame(minHeight: DesignTokens.Layout.minimumTapTarget)
    }

    private var displayTitle: String {
        if chapter.chapterNumber >= 0 {
            let formatted = MangaDetailViewModel.formatChapterNumber(chapter.chapterNumber)
            if chapter.name.localizedStandardContains(formatted) {
                return chapter.name
            }
            return String(localized: "Ch. \(formatted) — \(chapter.name)")
        }
        return chapter.name
    }
}
