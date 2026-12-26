import ReVisionCore
import WebKit

/// YouTube's own website. Signing in there works as it does in Safari, Premium included.
@Observable
final class Browser: NSObject {
    /// The video on screen, if the current page is one.
    private(set) var video: YouTubeLink?
    private(set) var canGoBack = false
    private(set) var isLoading = false

    @ObservationIgnored private var observations: [NSKeyValueObservation] = []
    @ObservationIgnored private(set) lazy var webView = makeWebView()

    static let home = URL(string: "https://www.youtube.com/")!

    private func makeWebView() -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.allowsBackForwardNavigationGestures = true
        webView.uiDelegate = self
        // YouTube changes pages without reloading. WebKit reports the new address either way.
        observations = [
            webView.observe(\.url) { [weak self] _, _ in self?.refresh() },
            webView.observe(\.canGoBack) { [weak self] _, _ in self?.refresh() },
            webView.observe(\.isLoading) { [weak self] _, _ in self?.refresh() },
        ]
        webView.load(URLRequest(url: Self.home))
        return webView
    }

    private nonisolated func refresh() {
        Task { @MainActor in
            video = webView.url.flatMap(YouTubeLink.init(url:))
            canGoBack = webView.canGoBack
            isLoading = webView.isLoading
        }
    }

    func goBack() { webView.goBack() }
    func reload() { webView.reload() }
    func goHome() { webView.load(URLRequest(url: Self.home)) }

    /// Stops whatever is playing on the page, so it doesn't talk over a saved video.
    func pause() {
        guard !observations.isEmpty else { return }  // never opened
        webView.pauseAllMediaPlayback()
    }
}

extension Browser: WKUIDelegate {
    /// Links that ask for a new window open in this one instead; there's nowhere else to put them.
    func webView(
        _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        webView.load(action.request)
        return nil
    }
}
