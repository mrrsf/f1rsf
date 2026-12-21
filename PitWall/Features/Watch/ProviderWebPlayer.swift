import SwiftUI
import WebKit

@MainActor
final class InAppPlayerState: ObservableObject {
    @Published var isLoading = true
    @Published var errorMessage: String?
    @Published var reloadID = 0

    func retry() {
        errorMessage = nil
        isLoading = true
        reloadID += 1
    }
}

enum InAppWebSource: Equatable {
    case provider(URL)
    case youtubePlaylist(String)

    var isYouTube: Bool {
        if case .youtubePlaylist = self { return true }
        return false
    }

    var html: String? {
        guard case let .youtubePlaylist(playlistID) = self else { return nil }
        return """
        <!doctype html>
        <html>
        <head>
          <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1">
          <style>
            html, body { margin: 0; width: 100%; height: 100%; overflow: hidden; background: #000; }
            iframe { position: absolute; inset: 0; width: 100%; height: 100%; border: 0; }
          </style>
        </head>
        <body>
          <div id="player"></div>
          <script>
            var player;
            function onYouTubeIframeAPIReady() {
              player = new YT.Player('player', {
                width: '100%', height: '100%',
                host: 'https://www.youtube-nocookie.com',
                playerVars: { listType: 'playlist', list: '\(playlistID)', playsinline: 1, rel: 0,
                              enablejsapi: 1, origin: 'https://com.rsf.pitwall' },
                events: { onError: function(event) {
                  window.webkit.messageHandlers.videoError.postMessage(event.data);
                }}
              });
            }
          </script>
          <script src="https://www.youtube.com/iframe_api"></script>
        </body>
        </html>
        """
    }

    var fallbackURL: URL {
        switch self {
        case let .provider(url): url
        case let .youtubePlaylist(id): URL(string: "https://www.youtube.com/playlist?list=\(id)")!
        }
    }
}

/// A normal provider-owned web player page, or a documented YouTube playlist iframe.
/// Persistent WKWebsiteDataStore cookies are retained for services that need a free account.
struct InAppWebView: UIViewRepresentable {
    let source: InAppWebSource
    @ObservedObject var state: InAppPlayerState

    func makeCoordinator() -> Coordinator { Coordinator(state: state) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        if source.isYouTube {
            configuration.userContentController.add(WeakScriptMessageHandler(context.coordinator), name: "videoError")
        }

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.backgroundColor = .black
        webView.scrollView.isScrollEnabled = !source.isYouTube
        webView.scrollView.bounces = !source.isYouTube
        webView.allowsBackForwardNavigationGestures = true
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        context.coordinator.load(source, in: webView)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.state = state
        context.coordinator.loadIfNeeded(source, reloadID: state.reloadID, in: webView)
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        private var source: InAppWebSource?
        private var handledReloadID = 0
        var state: InAppPlayerState

        init(state: InAppPlayerState) {
            self.state = state
            super.init()
        }

        func loadIfNeeded(_ newSource: InAppWebSource, reloadID: Int, in webView: WKWebView) {
            if source != newSource || reloadID != handledReloadID {
                load(newSource, in: webView)
                handledReloadID = reloadID
            }
        }

        func load(_ newSource: InAppWebSource, in webView: WKWebView) {
            source = newSource
            state.errorMessage = nil
            state.isLoading = true
            switch newSource {
            case let .provider(url):
                webView.load(URLRequest(url: url, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 30))
            case .youtubePlaylist:
                // Google documents this baseURL pattern as the iOS WKWebView app Referer.
                webView.loadHTMLString(newSource.html ?? "", baseURL: URL(string: "https://com.rsf.pitwall/"))
            }
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            state.isLoading = true
            state.errorMessage = nil
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            state.isLoading = false
            state.errorMessage = nil
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            fail(error)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            fail(error)
        }

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            // Provider sign-in and player links that request a new window stay in this in-app view.
            guard navigationAction.targetFrame == nil else { return nil }
            webView.load(navigationAction.request)
            return nil
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "videoError", let code = message.body as? Int else { return }
            state.isLoading = false
            state.errorMessage = "YouTube's embedded player reported playback error \(code). You can retry or open the official playlist on YouTube."
        }

        private func fail(_ error: Error) {
            state.isLoading = false
            state.errorMessage = error.localizedDescription
        }
    }
}

private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ target: WKScriptMessageHandler) { self.target = target }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

struct VideoPlayerSheet: View {
    let provider: VideoProvider
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @StateObject private var playerState = InAppPlayerState()

    private var source: InAppWebSource {
        switch provider.route {
        case let .providerPage(url): .provider(url)
        case let .youtubePlaylist(id): .youtubePlaylist(id)
        }
    }

    private var fallbackURL: URL {
        switch provider.route {
        case let .providerPage(url): url
        case let .youtubePlaylist(id): URL(string: "https://www.youtube.com/playlist?list=\(id)")!
        }
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                InAppWebView(source: source, state: playerState)
                    .background(.black)

                if playerState.isLoading {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Loading \(provider.name)…").font(.subheadline)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.top, 12)
                }

                if let error = playerState.errorMessage {
                    VStack(spacing: 12) {
                        Image(systemName: "wifi.exclamationmark").font(.largeTitle)
                        Text("The provider page did not load").font(.headline)
                        Text(error).font(.caption).multilineTextAlignment(.center).foregroundStyle(.secondary)
                        Button("Retry in Pit Wall") { playerState.retry() }.buttonStyle(.borderedProminent)
                        Button("Open the provider service") { openURL(fallbackURL) }.buttonStyle(.bordered)
                        Button("Back to providers") { dismiss() }.font(.subheadline)
                    }
                    .padding(22)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.black.opacity(0.94))
                }
            }
            .navigationTitle(provider.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { openURL(fallbackURL) } label: {
                        Label("Provider website", systemImage: "arrow.up.right.square")
                    }
                    .labelStyle(.iconOnly)
                    .accessibilityLabel("Open \(provider.name) outside the in-app player")
                }
            }
            .safeAreaInset(edge: .bottom) {
                if playerState.errorMessage == nil {
                    Text(provider.healthLabel)
                        .font(.caption2)
                        .foregroundStyle(Theme.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(.ultraThinMaterial)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
