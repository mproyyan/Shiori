import ShioriUI
import SwiftUI

/// Displays a cached, downsampled manga cover with a consistent 2:3 aspect placeholder.
struct CoverImageView: View {
    let urlString: String?
    let title: String
    var cornerRadius: Double = DesignTokens.CornerRadius.small
    var headers: [String: String]? = nil

    @Environment(\.appEnvironment) private var environment
    @State private var loadedImage: UIImage?

    var body: some View {
        Color.clear
            .aspectRatio(DesignTokens.Layout.coverAspectRatio, contentMode: .fit)
            .overlay {
                ZStack {
                    Rectangle()
                        .fill(.quaternary)

                    if let loadedImage {
                        Image(uiImage: loadedImage)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Image(systemName: "book.closed")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                }
            }
            .clipped()
            .clipShape(.rect(cornerRadius: cornerRadius))
            .contentShape(.rect(cornerRadius: cornerRadius))
            .accessibilityLabel("Cover for \(title)")
            .task(id: urlString) {
                await loadCover()
            }
    }

    private func loadCover() async {
        guard let urlString, !urlString.isEmpty else {
            loadedImage = nil
            return
        }
        let cache = environment?.coverCache ?? .shared
        let image = await cache.image(for: urlString, headers: headers)
        guard !Task.isCancelled else { return }
        loadedImage = image
    }
}
