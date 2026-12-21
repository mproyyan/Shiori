import ShioriExtensions
import SwiftUI
import WebKit

/// Manual in-app verification sheet allowing users to complete Cloudflare/anti-bot checks or sign in.
/// Syncs cookies from an isolated non-persistent `WKWebsiteDataStore` back to `SourceCookieStore` when dismissed.
struct ChallengeWebViewSheet: View {
    let sourceID: String
    let initialURL: URL
    let cookieStore: SourceCookieStore
    let onComplete: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var webView: WKWebView?

    var body: some View {
        NavigationStack {
            IsolatedWebViewContainer(
                sourceID: sourceID,
                initialURL: initialURL,
                cookieStore: cookieStore,
                onWebViewReady: { webView = $0 }
            )
            .navigationTitle(initialURL.host ?? "Verification")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Reload") {
                        webView?.reload()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        syncAndDismiss()
                    }
                }
            }
        }
    }

    private func syncAndDismiss() {
        guard let webView else {
            onComplete()
            dismiss()
            return
        }
        let store = webView.configuration.websiteDataStore.httpCookieStore
        store.getAllCookies { cookies in
            Task { @MainActor in
                cookieStore.syncCookies(cookies, for: sourceID)
                onComplete()
                dismiss()
            }
        }
    }
}

private struct IsolatedWebViewContainer: UIViewRepresentable {
    let sourceID: String
    let initialURL: URL
    let cookieStore: SourceCookieStore
    let onWebViewReady: (WKWebView) -> Void

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()

        let existingCookies = cookieStore.allCookies(for: sourceID)
        let webView = WKWebView(frame: .zero, configuration: config)
        onWebViewReady(webView)

        let wkCookies = config.websiteDataStore.httpCookieStore
        if existingCookies.isEmpty {
            webView.load(URLRequest(url: initialURL))
        } else {
            let group = DispatchGroup()
            for cookie in existingCookies {
                group.enter()
                wkCookies.setCookie(cookie) { group.leave() }
            }
            group.notify(queue: .main) {
                webView.load(URLRequest(url: initialURL))
            }
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
