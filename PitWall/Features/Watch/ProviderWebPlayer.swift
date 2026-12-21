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
    /// YouTube with its own controls hidden; Pit Wall's native controls drive it through the IFrame API.
    case youtubeNative(String)

    var isYouTube: Bool {
        switch self { case .youtubePlaylist, .youtubeNative: true; case .provider: false }
    }

    var html: String? {
        if case let .youtubeNative(playlistID) = self { return Self.nativeHTML(playlistID) }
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
        case let .youtubePlaylist(id), let .youtubeNative(id): URL(string: "https://www.youtube.com/playlist?list=\(id)")!
        }
    }

    static func nativeHTML(_ playlistID: String) -> String {
        """
        <!doctype html>
        <html><head>
          <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1">
          <style>html,body{margin:0;width:100%;height:100%;overflow:hidden;background:#000}
          iframe{position:absolute;inset:0;width:100%;height:100%;border:0}</style>
        </head><body>
          <div id="player"></div>
          <script>
            var player;
            function post(o){ try { window.webkit.messageHandlers.yt.postMessage(o); } catch(e){} }
            function onYouTubeIframeAPIReady() {
              player = new YT.Player('player', {
                width:'100%', height:'100%', host:'https://www.youtube-nocookie.com',
                playerVars:{ listType:'playlist', list:'\(playlistID)', playsinline:1, rel:0, controls:0,
                             disablekb:1, fs:0, iv_load_policy:3, enablejsapi:1, origin:'https://com.rsf.pitwall' },
                events:{
                  onReady:function(){ setInterval(function(){
                    var d = player.getVideoData ? player.getVideoData() : {};
                    post({s:player.getPlayerState(), t:player.getCurrentTime()||0, d:player.getDuration()||0,
                          m:player.isMuted(), title:(d&&d.title)||'', i:player.getPlaylistIndex(),
                          n:(player.getPlaylist()||[]).length});
                  }, 400); },
                  onError:function(e){ window.webkit.messageHandlers.videoError.postMessage(e.data); }
                }
              });
            }
          </script>
          <script src="https://www.youtube.com/iframe_api"></script>
        </body></html>
        """
    }
}

/// Mirrors the YouTube player's state and sends it commands, so the controls can be native SwiftUI.
@MainActor
final class YouTubeBridge: ObservableObject {
    @Published var ready = false
    @Published var playing = false
    @Published var buffering = false
    @Published var time: Double = 0
    @Published var duration: Double = 0
    @Published var muted = false
    @Published var title = ""
    @Published var index = 0
    @Published var count = 0
    weak var web: WKWebView?
    /// Ignore position updates briefly after a seek so the scrubber doesn't jump back.
    private var holdUntil = Date.distantPast

    private func js(_ code: String) { web?.evaluateJavaScript("player && \(code)") }
    func togglePlay() { js(playing ? "player.pauseVideo()" : "player.playVideo()"); playing.toggle() }
    func seek(to t: Double) { time = t; holdUntil = Date().addingTimeInterval(1.2); js("player.seekTo(\(t), true)") }
    func skip(_ d: Double) { seek(to: min(max(0, time + d), max(duration - 1, 0))) }
    func next() { js("player.nextVideo()") }
    func previous() { if time > 5 { seek(to: 0) } else { js("player.previousVideo()") } }
    func toggleMute() { js(muted ? "player.unMute()" : "player.mute()"); muted.toggle() }

    func update(_ m: [String: Any]) {
        ready = true
        let state = (m["s"] as? Int) ?? -1          // 1 playing, 2 paused, 3 buffering, 0 ended
        playing = state == 1 || state == 3
        buffering = state == 3
        if Date() > holdUntil { time = (m["t"] as? Double) ?? time }
        duration = (m["d"] as? Double) ?? duration
        muted = (m["m"] as? Bool) ?? muted
        if let t = m["title"] as? String, !t.isEmpty { title = t }
        index = (m["i"] as? Int) ?? index
        count = (m["n"] as? Int) ?? count
    }
}

/// A normal provider-owned web player page, or a documented YouTube playlist iframe.
/// Persistent WKWebsiteDataStore cookies are retained for services that need a free account.
struct InAppWebView: UIViewRepresentable {
    let source: InAppWebSource
    @ObservedObject var state: InAppPlayerState
    var bridge: YouTubeBridge? = nil

    func makeCoordinator() -> Coordinator { Coordinator(state: state, bridge: bridge) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = bridge == nil ? .all : []
        configuration.allowsPictureInPictureMediaPlayback = true
        configuration.allowsAirPlayForMediaPlayback = true
        // Lets a provider's own full-screen button use iOS's native full-screen video.
        configuration.preferences.isElementFullscreenEnabled = true
        if source.isYouTube {
            configuration.userContentController.add(WeakScriptMessageHandler(context.coordinator), name: "videoError")
        }
        if bridge != nil {
            configuration.userContentController.add(WeakScriptMessageHandler(context.coordinator), name: "yt")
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
        bridge?.web = webView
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
        let bridge: YouTubeBridge?

        init(state: InAppPlayerState, bridge: YouTubeBridge?) {
            self.state = state
            self.bridge = bridge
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
            case .youtubePlaylist, .youtubeNative:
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
            if message.name == "yt", let body = message.body as? [String: Any] {
                state.isLoading = false
                bridge?.update(body)
                return
            }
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

