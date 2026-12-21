import ShioriCore
import ShioriUI
import SwiftUI

/// Row displaying a recently read manga chapter with cover thumbnail and Resume action.
struct HistoryRowView: View {
    let entry: HistoryEntry
    let onOpenDetail: () -> Void
    let onResume: () -> Void

    var body: some View {
        HStack(spacing: DesignTokens.Spacing.medium) {
            Button(action: onOpenDetail) {
                HStack(spacing: DesignTokens.Spacing.medium) {
                    CoverImageView(urlString: entry.thumbnailURL, title: entry.mangaTitle)
                        .frame(width: 44)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.mangaTitle)
                            .font(.headline)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(entry.chapterName)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Text(entry.lastReadAt, format: .relative(presentation: .named))
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            .buttonStyle(.plain)

            Spacer(minLength: 0)

            Button("Resume", systemImage: "play.fill", action: onResume)
                .labelStyle(.iconOnly)
                .buttonStyle(.bordered)
                .frame(minWidth: DesignTokens.Layout.minimumTapTarget, minHeight: DesignTokens.Layout.minimumTapTarget)
                .accessibilityLabel("Resume \(entry.mangaTitle), \(entry.chapterName)")
        }
    }
}
