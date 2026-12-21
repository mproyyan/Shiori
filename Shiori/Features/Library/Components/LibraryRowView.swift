import ShioriCore
import ShioriUI
import SwiftUI

/// List display row for the Library screen.
struct LibraryRowView: View {
    let manga: LibraryMangaSummary

    var body: some View {
        HStack(spacing: DesignTokens.Spacing.medium) {
            CoverImageView(urlString: manga.thumbnailURL, title: manga.title)
                .frame(width: 48)

            VStack(alignment: .leading, spacing: DesignTokens.Spacing.xSmall) {
                Text(manga.title)
                    .font(.headline)
                    .lineLimit(2)
                Text("^[\(manga.totalChapters) chapter](inflect: true)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if manga.unreadCount > 0 {
                Text(manga.unreadCount, format: .number)
                    .font(.subheadline)
                    .bold()
                    .foregroundStyle(.white)
                    .padding(.horizontal, DesignTokens.Spacing.small)
                    .padding(.vertical, 4)
                    .background(.tint, in: .capsule)
            }
        }
        .frame(minHeight: DesignTokens.Layout.minimumTapTarget)
        .accessibilityElement(children: .combine)
    }
}
