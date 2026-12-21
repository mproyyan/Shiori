import ShioriUI
import SwiftUI

/// Full-screen placeholder presented when launching the reader route in Milestone 0.
struct ReaderPlaceholderView: View {
    let item: ReaderPresentationItem
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ContentUnavailableView(
                "Reader Preview",
                systemImage: "book.pages",
                description: Text("Manga ID \(item.mangaID), Chapter ID \(item.chapterID). The native reader engine arrives in Milestone 2.")
            )
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark", action: closeReader)
                        .frame(minWidth: DesignTokens.Layout.minimumTapTarget, minHeight: DesignTokens.Layout.minimumTapTarget)
                }
            }
        }
    }

    private func closeReader() {
        dismiss()
    }
}
