import ShioriExtensions
import SwiftUI
import WebKit

/// Manual in-app verification sheet allowing users to complete Cloudflare/anti-bot checks or sign in.
/// Syncs cookies from an isolated non-persistent `WKWebsiteDataStore` back to `SourceCookieStore` when dismissed.
struct ChallengeWebViewSheet: View {
    struct Request: Identifiable, Sendable {
        let id = UUID()
        let sourceID: String
        let url: URL
    }

    let sourceID: String
    let initialURL: URL
    let cookieStore: SourceCookieStore
    let onComplete: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.appEnvironment) private var environment
    @State private var webView: WKWebView?
    @State private var didComplete = false

    private var sessionManager: WebViewSessionManager {
        environment?.webViewSessionManager ?? .shared
    }

    var body: some View {
        NavigationStack {
            IsolatedWebViewContainer(
                sourceID: sourceID,
                initialURL: initialURL,
                cookieStore: cookieStore,
                sessionManager: sessionManager,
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
        .onDisappear {
            guard !didComplete else { return }
            syncCookiesAndUserAgent {
                completeOnce()
            }
        }
    }

    private func syncAndDismiss() {
        syncCookiesAndUserAgent {
            completeOnce()
            dismiss()
        }
    }

    private func completeOnce() {
        guard !didComplete else { return }
        didComplete = true
        onComplete()
    }

    private func syncCookiesAndUserAgent(completion: @escaping @MainActor () -> Void) {
        guard let webView else {
            completion()
            return
        }
        let targetSourceID = sourceID
        let targetCookieStore = cookieStore
        let targetSessionManager = sessionManager
        webView.evaluateJavaScript("navigator.userAgent") { result, _ in
            let ua = result as? String
            let store = webView.configuration.websiteDataStore.httpCookieStore
            store.getAllCookies { cookies in
                Task { @MainActor in
                    if let ua {
                        targetCookieStore.setUserAgent(ua, for: targetSourceID)
                    }
                    targetCookieStore.syncCookies(cookies, for: targetSourceID)
                    targetSessionManager.invalidateCachedWebView(for: targetSourceID)
                    completion()
                }
            }
        }
    }
}

private struct IsolatedWebViewContainer: UIViewRepresentable {
    let sourceID: String
    let initialURL: URL
    let cookieStore: SourceCookieStore
    let sessionManager: WebViewSessionManager
    let onWebViewReady: (WKWebView) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(sourceID: sourceID, cookieStore: cookieStore)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = sessionManager.dataStore(for: sourceID)

        let existingCookies = cookieStore.allCookies(for: sourceID)
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        if let savedUA = cookieStore.userAgent(for: sourceID) {
            webView.customUserAgent = savedUA
        }
        onWebViewReady(webView)

        let wkCookies = config.websiteDataStore.httpCookieStore
        wkCookies.getAllCookies { storeCookies in
            if storeCookies.isEmpty && !existingCookies.isEmpty {
                let group = DispatchGroup()
                for cookie in existingCookies {
                    group.enter()
                    wkCookies.setCookie(cookie) { group.leave() }
                }
                group.notify(queue: .main) {
                    webView.load(URLRequest(url: initialURL))
                }
            } else {
                webView.load(URLRequest(url: initialURL))
            }
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        private let sourceID: String
        private let cookieStore: SourceCookieStore

        init(sourceID: String, cookieStore: SourceCookieStore) {
            self.sourceID = sourceID
            self.cookieStore = cookieStore
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            let targetSourceID = sourceID
            let targetCookieStore = cookieStore
            webView.evaluateJavaScript("navigator.userAgent") { result, _ in
                let ua = result as? String
                webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
                    Task { @MainActor in
                        if let ua {
                            targetCookieStore.setUserAgent(ua, for: targetSourceID)
                        }
                        if !cookies.isEmpty {
                            targetCookieStore.syncCookies(cookies, for: targetSourceID)
                        }
                    }
                }
            }
        }
    }
}
