import ReVisionCore
import SwiftUI
import WebKit

struct BrowseView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let browser = model.browser
        WebPageView(webView: browser.webView)
            .opacity(browser.problem == nil ? 1 : 0)
            .overlay {
                if let problem = browser.problem {
                    ContentUnavailableView {
                        Label("YouTube didn't load", systemImage: "wifi.slash")
                    } description: {
                        Text("\(problem) The videos in your library play without a connection.")
                    } actions: {
                        Button("Try again") { browser.reload() }
                    }
                }
            }
            .toolbar {
                ToolbarItemGroup(placement: .bottomOrnament) {
                    Button("Back", systemImage: "chevron.backward") { browser.goBack() }
                        .disabled(!browser.canGoBack)
                    Button("Home", systemImage: "house") { browser.goHome() }
                    Button("Reload", systemImage: "arrow.clockwise") { browser.reload() }
                    SurroundingsMenu()
                    SaveButton(video: browser.video)
                }
            }
    }
}

/// Saves the video on the page. Pinch and hold to choose another quality.
private struct SaveButton: View {
    @Environment(AppModel.self) private var model
    let video: YouTubeLink?

    var body: some View {
        if let video, model.downloads.isSaved(video) {
            Label("Saved", systemImage: "checkmark.circle.fill")
                .labelStyle(.titleAndIcon)
                .padding(.horizontal)
        } else if let video, model.downloads.isSaving(video) {
            Label("Saving", systemImage: "arrow.down.circle.dotted")
                .labelStyle(.titleAndIcon)
                .padding(.horizontal)
        } else {
            Menu {
                ForEach(VideoQuality.allCases.reversed(), id: \.self) { quality in
                    Button(quality.name) { save(at: quality) }
                }
            } label: {
                Label("Save", systemImage: "arrow.down.circle")
                    .labelStyle(.titleAndIcon)
            } primaryAction: {
                save(at: nil)
            }
            .disabled(video == nil)
            .help("Open a video to save it")
        }
    }

    private func save(at quality: VideoQuality?) {
        if let video { model.downloads.save(video, quality: quality) }
    }
}

private struct WebPageView: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ webView: WKWebView, context: Context) {}
}

extension VideoQuality {
    var name: String {
        switch self {
        case .p720: "720p"
        case .p1080: "1080p"
        case .p1440: "1440p"
        case .p2160: "4K"
        case .p4320: "8K"
        }
    }
}
