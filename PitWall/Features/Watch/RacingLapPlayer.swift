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
    @StateObject private var clock = VideoClock()
    @State private var selection: Int?
    @State private var backup = 0
    @State private var attempt = 0
    @State private var loading = true
    @State private var failed = false

    private var feeds: [RacingLap.Feed] { row.english() }
    private var index: Int { selection ?? feeds.firstIndex { $0.name.lowercased().replacingOccurrences(of: " ", with: "") == "f1tv" } ?? 0 }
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
            if height != .compact && !showMap {
                Text(row.title).font(.headline).lineLimit(1).padding(.bottom, 6)
            }
            GeometryReader { geo in
                let side = geo.size.width > geo.size.height && geo.size.width >= 560
                let layout = side ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
                let width = geo.size.width * (side && showMap ? 0.56 : 1)
                let available = geo.size.height * (showMap && !side ? 0.46 : 1)
                layout {
                    VStack(spacing: 0) {
                        picture.frame(width: width, height: max(1, min(width * 9 / 16, available - 78)))
                        TransportBar(clock: clock, live: row.isLive)
                    }.frame(width: width)
                    if showMap { BroadcastMap(row: row, clock: clock, feed: feeds.indices.contains(index) ? feeds[index].name : "") }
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
                LapFrame(url: players[backup], clock: clock) { success in
                    guard attempt == token, !failed else { return }
                    if success { if loading { loading = false } } else { advance() }
                }
                .allowsHitTesting(false)
                .id(token)
                .task(id: token) {
                    do { try await Task.sleep(for: .seconds(20)) } catch { return }
                    if loading && attempt == token { advance() }
                }
                if loading || clock.tick.buffering { ProgressView().allowsHitTesting(false) }
                else if !clock.tick.running {
                    Button { clock.send("play") } label: {
                        Image(systemName: "play.circle.fill").font(.system(size: 48))
                            .background(.black.opacity(0.45), in: Circle())
                    }.accessibilityLabel("Play video")
                }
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
        selection = i
        backup = 0
        reset()
    }
    private func reset() {
        clock.reset()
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
    let clock: VideoClock
    let result: (Bool) -> Void

    func makeCoordinator() -> Delegate { Delegate(result, clock) }
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.allowsInlineMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        config.preferences.isElementFullscreenEnabled = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.userContentController.addUserScript(WKUserScript(source: VideoClock.script, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        config.userContentController.add(context.coordinator, name: "pitClock")
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = context.coordinator
        web.scrollView.isScrollEnabled = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.isOpaque = false
        web.backgroundColor = .black
        let src = url.absoluteString.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;").replacingOccurrences(of: "<", with: "&lt;")
        let rules = """
        [
          {
            "trigger": {
              "url-filter": ".*",
              "resource-type": [
                "script",
                "image",
                "style-sheet",
                "font",
                "document"
              ]
            },
            "action": {
              "type": "block"
            }
          },
          {
            "trigger": {
              "url-filter": "^https://weellz[.]live/"
            },
            "action": {
              "type": "ignore-previous-rules"
            }
          },
          {
            "trigger": {
              "url-filter": "^https://[a-z0-9.-]+[.]weellz[.]live/"
            },
            "action": {
              "type": "ignore-previous-rules"
            }
          },
          {
            "trigger": {
              "url-filter": "^https://jwpcdn[.]com/"
            },
            "action": {
              "type": "ignore-previous-rules"
            }
          },
          {
            "trigger": {
              "url-filter": "^https://[a-z0-9.-]+[.]jwpcdn[.]com/"
            },
            "action": {
              "type": "ignore-previous-rules"
            }
          },
          {
            "trigger": {
              "url-filter": "^https://jwplayer[.]com/"
            },
            "action": {
              "type": "ignore-previous-rules"
            }
          },
          {
            "trigger": {
              "url-filter": "^https://[a-z0-9.-]+[.]jwplayer[.]com/"
            },
            "action": {
              "type": "ignore-previous-rules"
            }
          },
          {
            "trigger": {
              "url-filter": "^https://cdn[.]jsdelivr[.]net/"
            },
            "action": {
              "type": "ignore-previous-rules"
            }
          },
          {
            "trigger": {
              "url-filter": "^https://[a-z0-9.-]+[.]cdn[.]jsdelivr[.]net/"
            },
            "action": {
              "type": "ignore-previous-rules"
            }
          },
          {
            "trigger": {
              "url-filter": "^https://racinglap[.]net/"
            },
            "action": {
              "type": "ignore-previous-rules"
            }
          },
          {
            "trigger": {
              "url-filter": "^https://[a-z0-9.-]+[.]racinglap[.]net/"
            },
            "action": {
              "type": "ignore-previous-rules"
            }
          },
          {
            "trigger": {
              "url-filter": "^https://com[.]rsf[.]pitwall/"
            },
            "action": {
              "type": "ignore-previous-rules"
            }
          },
          {
            "trigger": {
              "url-filter": "^https://[a-z0-9.-]+[.]com[.]rsf[.]pitwall/"
            },
            "action": {
              "type": "ignore-previous-rules"
            }
          }
        ]
        """
        let html = """
        <!doctype html><meta name="viewport" content="width=device-width, initial-scale=1">
        <style>body,iframe{background:black;margin:0;border:0;width:100%;height:100%;position:absolute;inset:0;overflow:hidden}</style>
        <iframe src="\(src)" allowfullscreen allow="autoplay; fullscreen; encrypted-media; picture-in-picture"></iframe>
        """
        let delegate = context.coordinator
        WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "pit-safe-v2", encodedContentRuleList: rules) { [weak web, weak delegate] list, _ in
            guard let web, let delegate, web.navigationDelegate != nil else { return }
            guard let list else { delegate.result(false); return }
            web.configuration.userContentController.add(list)
            web.loadHTMLString(html, baseURL: URL(string: "https://com.rsf.pitwall/"))
        }
        return web
    }
    func updateUIView(_ web: WKWebView, context: Context) {}
    static func dismantleUIView(_ web: WKWebView, coordinator: Delegate) {
        web.configuration.userContentController.removeScriptMessageHandler(forName: "pitClock")
        web.navigationDelegate = nil
        web.stopLoading()
        web.pauseAllMediaPlayback()
    }

    @MainActor final class Delegate: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        let clock: VideoClock
        let result: (Bool) -> Void
        private var started = false
        init(_ result: @escaping (Bool) -> Void, _ clock: VideoClock) { self.result = result; self.clock = clock }
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.securityOrigin.host == "weellz.live",
                  let web = message.webView, web.navigationDelegate === self,
                  let a = message.body as? [NSNumber], a.count == 6,
                  (0...604800).contains(a[0].doubleValue), (0...604800).contains(a[1].doubleValue) else { return }
            if a[5].boolValue { result(false); return }
            clock.frame = message.frameInfo
            clock.web = web
            if !clock.ready { clock.ready = true }
            result(true)
            clock.tick = .init(time: a[0].doubleValue, duration: a[1].doubleValue, running: a[2].boolValue, buffering: a[3].boolValue, muted: a[4].boolValue)
        }
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let frame = action.targetFrame else { decisionHandler(.cancel); return }
            if !frame.isMainFrame && action.request.url?.host != "weellz.live" { decisionHandler(.cancel); return }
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

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { result(false) }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { result(false) }
    }
}
