import ReVisionCore
import WebKit

/// YouTube's own website. Google sometimes refuses to sign people in outside its own apps and big-name
/// browsers, so nothing here depends on being signed in.
@Observable
final class Browser: NSObject {
    /// The video on screen, if the current page is one.
    private(set) var video: YouTubeLink?
    private(set) var canGoBack = false
    /// Why the last page didn't load, such as having no connection.
    private(set) var problem: String?

    @ObservationIgnored private var observations: [NSKeyValueObservation] = []
    @ObservationIgnored private(set) lazy var webView = makeWebView()
    @ObservationIgnored private var unloaded: URL?

    static let home = URL(string: "https://www.youtube.com/")!

    private func makeWebView() -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.allowsBackForwardNavigationGestures = true
        webView.uiDelegate = self
        webView.navigationDelegate = self
        // YouTube changes pages without reloading. WebKit reports the new address either way.
        observations = [
            webView.observe(\.url) { [weak self] _, _ in self?.refresh() },
            webView.observe(\.canGoBack) { [weak self] _, _ in self?.refresh() },
        ]
        webView.load(URLRequest(url: Self.home))
        return webView
    }

    private nonisolated func refresh() {
        Task { @MainActor in
            video = webView.url.flatMap(YouTubeLink.init(url:))
            canGoBack = webView.canGoBack
        }
    }

    func goBack() { webView.goBack() }
    func reload() {
        if let unloaded { webView.load(URLRequest(url: unloaded)) } else { webView.reload() }
    }
    func goHome() { webView.load(URLRequest(url: Self.home)) }

    /// Stops whatever is playing on the page, so it doesn't talk over a saved video.
    func pause() {
        guard !observations.isEmpty else { return }  // never opened
        webView.pauseAllMediaPlayback()
    }
}

extension Browser: WKNavigationDelegate {
    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        problem = nil
        unloaded = nil
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        let error = error as NSError
        // Only trouble on the network counts. Moving on before a page arrives isn't a failure.
        guard error.domain == NSURLErrorDomain, error.code != NSURLErrorCancelled else { return }
        problem = error.localizedDescription
        unloaded = error.userInfo[NSURLErrorFailingURLErrorKey] as? URL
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
