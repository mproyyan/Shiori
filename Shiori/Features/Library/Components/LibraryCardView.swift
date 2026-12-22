import ShioriCore
import ShioriUI
import SwiftUI

/// Grid card displaying a manga cover, title, and unread badge in Compact or Comfortable density.
struct LibraryCardView: View {
    let manga: LibraryMangaSummary
    let isCompact: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.xSmall) {
            ZStack(alignment: .topLeading) {
                CoverImageView(urlString: manga.thumbnailURL, title: manga.title)

                if isCompact {
                    LinearGradient(
                        colors: [.clear, .black.opacity(0.75)],
                        startPoint: .center,
                        endPoint: .bottom
                    )
                    .clipShape(.rect(cornerRadius: DesignTokens.CornerRadius.small))
                    .allowsHitTesting(false)

                    VStack {
                        Spacer()
                        Text(manga.title)
                            .font(.subheadline)
                            .bold()
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(DesignTokens.Spacing.small)
                    }
                    .allowsHitTesting(false)
                }

                if manga.unreadCount > 0 {
                    Text(manga.unreadCount, format: .number)
                        .font(.caption)
                        .bold()
                        .foregroundStyle(.white)
                        .padding(.horizontal, DesignTokens.Spacing.small)
                        .padding(.vertical, 2)
                        .background(.tint, in: .capsule)
                        .padding(DesignTokens.Spacing.xSmall)
                }
            }

            if !isCompact {
                Text(manga.title)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .lineLimit(2, reservesSpace: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(.isButton)
    }

    private var accessibilityText: String {
        if manga.unreadCount > 0 {
            String(localized: "\(manga.title), \(manga.unreadCount) unread chapters")
        } else {
            String(localized: "\(manga.title), all chapters read")
        }
    }
}
