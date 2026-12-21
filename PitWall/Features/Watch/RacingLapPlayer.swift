import SwiftUI
import WebKit

struct RacingLapPlayer: View {
    let row: RacingLap.Session
    @State private var showMap: Bool
    init(row: RacingLap.Session, showMap: Bool = false) {
        self.row = row
        _showMap = State(initialValue: showMap)
    }
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var height
    @AppStorage("pitwall.commentary") private var preferred = "Sky Sports"
    @State private var selection: Int?
    @State private var backup = 0
    @State private var attempt = 0
    @State private var loading = true
    @State private var failed = false

    private var feeds: [RacingLap.Feed] { row.english() }
    private var index: Int { selection ?? feeds.firstIndex { $0.name == preferred } ?? 0 }
    private var players: [URL] { feeds.indices.contains(index) ? feeds[index].players : [] }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Done") { dismiss() }
                Spacer()
                Button { showMap.toggle() } label: {
                    Label(showMap ? "Hide map" : "Map", systemImage: showMap ? "map.fill" : "map")
                        .font(.subheadline.bold())
                }
                Spacer()
                Menu {
                    ForEach(feeds.indices, id: \.self) { i in
                        Button { choose(i) } label: {
                            Label(feeds[i].name, systemImage: index == i ? "checkmark" : "waveform")
                        }
                    }
                    if players.count > 1 {
                        Button("Switch server") { backup = (backup + 1) % players.count; reset() }
                    }
                    Button("Reload video") { reset() }
                } label: { Label("Feed", systemImage: "waveform") }
            }.padding(.horizontal).frame(minHeight: 44)
            if height != .compact {
                Text(row.title).font(.headline).lineLimit(1).padding(.bottom, 6)
            }
            GeometryReader { geo in
                let side = geo.size.width > geo.size.height && geo.size.width >= 560
                let layout = side ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
                let width = geo.size.width * (side && showMap ? 0.56 : 1)
                let available = geo.size.height * (showMap && !side ? 0.46 : 1)
                layout {
                    picture.frame(width: width, height: min(width * 9 / 16, available))
                    if showMap { BroadcastMap(row: row) }
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
            if !showMap && height != .compact && !feeds.isEmpty {
                Picker("Commentary", selection: Binding(get: { index }, set: { choose($0) })) {
                    ForEach(feeds.indices, id: \.self) { i in Text(feeds[i].name).tag(i) }
                }.pickerStyle(.segmented).padding()
                Text("Switching feeds restarts the player.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .tint(.white)
    }

    private var picture: some View {
        ZStack {
            Color.black
            if players.indices.contains(backup), !failed {
                let token = attempt
                LapFrame(url: players[backup]) { success in
                    guard attempt == token, !failed else { return }
                    if success { loading = false } else { advance() }
                }
                .id(token)
                .task(id: token) {
                    do { try await Task.sleep(for: .seconds(20)) } catch { return }
                    if loading && attempt == token { advance() }
                }
                if loading { ProgressView().allowsHitTesting(false) }
            } else {
                VStack {
                    Text("Player unavailable").font(.headline)
                    Button("Try again") { backup = 0; reset() }.buttonStyle(.bordered)
                }
            }
        }
    }

    private func choose(_ i: Int) {
        guard feeds.indices.contains(i) else { return }
        preferred = feeds[i].name
        selection = i
        backup = 0
        reset()
    }
    private func reset() {
        loading = true
        failed = false
        attempt += 1
    }
    private func advance() {
        if backup + 1 < players.count { backup += 1; reset() }
        else { failed = true; loading = false }
    }
}

private struct LapFrame: UIViewRepresentable {
    let url: URL
    let result: (Bool) -> Void

    func makeCoordinator() -> Delegate { Delegate(result) }
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.allowsInlineMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        config.preferences.isElementFullscreenEnabled = true
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = context.coordinator
        web.scrollView.isScrollEnabled = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.isOpaque = false
        web.backgroundColor = .black
        let src = url.absoluteString.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;").replacingOccurrences(of: "<", with: "&lt;")
        web.loadHTMLString("""
        <!doctype html><meta name="viewport" content="width=device-width, initial-scale=1">
        <style>body,iframe{background:black;margin:0;border:0;width:100%;height:100%;position:absolute;inset:0;overflow:hidden}</style>
        <iframe src="\(src)" allowfullscreen allow="autoplay; fullscreen; encrypted-media; picture-in-picture"></iframe>
        """, baseURL: URL(string: "https://com.rsf.pitwall/"))
        return web
    }
    func updateUIView(_ web: WKWebView, context: Context) {}
    static func dismantleUIView(_ web: WKWebView, coordinator: Delegate) {
        web.navigationDelegate = nil
        web.stopLoading()
        web.pauseAllMediaPlayback()
    }

    final class Delegate: NSObject, WKNavigationDelegate {
        let result: (Bool) -> Void
        private var started = false
        init(_ result: @escaping (Bool) -> Void) { self.result = result }
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let frame = action.targetFrame else { decisionHandler(.cancel); return }
            if frame.isMainFrame {
                guard !started else { decisionHandler(.cancel); return }
                started = true
            }
            decisionHandler(.allow)
        }
        func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                     decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
            if let http = response.response as? HTTPURLResponse, http.url?.host == "weellz.live",
               http.statusCode >= 400 {
                decisionHandler(.cancel)
                result(false)
            } else { decisionHandler(.allow) }
        }
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { result(false) }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { result(true) }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { result(false) }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { result(false) }
    }
}
