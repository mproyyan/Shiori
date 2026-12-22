import ShioriCore
import SwiftUI

/// Reusable horizontal carousel row rendering a single source's global search state.
struct GlobalSearchSourceRowView: View {
    let source: MangaSource
    let state: GlobalSearchRowState?
    let canVerifyInWebView: Bool
    let onSelectEntry: (RemoteMangaDTO) -> Void
    let onRetry: () -> Void
    let onVerifyInWebView: (URL) -> Void

    var body: some View {
        switch state {
        case .loading:
            HStack(spacing: 8) {
                ProgressView()
                Text("Searching…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 8)
        case .results(let entries):
            let headers = source.baseURL.map { ["Referer": $0.hasSuffix("/") ? $0 : "\($0)/"] }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(entries, id: \.url) { item in
                        Button {
                            onSelectEntry(item)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                CoverImageView(urlString: item.thumbnailURL, title: item.title, headers: headers)
                                    .frame(width: 96)
                                Text(item.title)
                                    .font(.caption)
                                    .lineLimit(2, reservesSpace: true)
                                    .multilineTextAlignment(.leading)
                                    .frame(width: 96, alignment: .leading)
                                    .foregroundStyle(.primary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)
            }
        case .empty:
            Text("No matches")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .failed(let error):
            VStack(alignment: .leading, spacing: 8) {
                Text(error.localizedDescription)
                    .font(.caption)
                    .foregroundStyle(.orange)
                HStack(spacing: 8) {
                    Button("Retry", action: onRetry)
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                    if case .challengeRequired(let url) = error,
                       canVerifyInWebView,
                       let challengeURL = url ?? source.baseURL.flatMap(URL.init(string:)) {
                        Button("Verify in WebView") {
                            onVerifyInWebView(challengeURL)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                }
            }
        case nil:
            Text("Press Search to search all extensions.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
