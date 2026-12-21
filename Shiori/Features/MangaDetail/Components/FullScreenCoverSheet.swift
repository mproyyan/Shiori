import ShioriUI
import SwiftUI

/// Full-screen cover artwork viewer triggered from Manga Detail.
struct FullScreenCoverSheet: View {
    let urlString: String?
    let title: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                CoverImageView(urlString: urlString, title: title, cornerRadius: DesignTokens.CornerRadius.medium)
                    .padding(DesignTokens.Spacing.large)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark", action: closeSheet)
                        .foregroundStyle(.white)
                }
            }
        }
    }

    private func closeSheet() {
        dismiss()
    }
}
