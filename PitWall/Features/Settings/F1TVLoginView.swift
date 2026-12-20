import SwiftUI
import WebKit

/// Optional: sign in to your own F1 TV account so the live map shows exact GPS positions and
/// live car telemetry. Pit Wall only keeps the subscription token F1 gives your browser
/// (in the Keychain on this phone). Everything else in the app works without it.
struct F1TVLoginView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var showWeb = false
    @State private var pasted = ""

    var body: some View {
        List {
            Section {
                if let info = settings.f1tvTokenInfo {
                    Label(info.active ? "Signed in, subscription active" : "Signed in, but no active F1 TV subscription",
                          systemImage: info.active ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(info.active ? Theme.green : Theme.yellow)
                    Text("Expires \(info.expires.formatted(date: .abbreviated, time: .shortened))").font(.caption)
                    Button("Sign out", role: .destructive) { settings.f1tvToken = nil }
                } else {
                    Button { showWeb = true } label: { Label("Sign in with F1 TV", systemImage: "person.crop.circle.badge.checkmark") }
                }
            } footer: {
                Text("Optional. Since late 2025 F1 only sends live car positions and telemetry to F1 TV subscribers. Without it the live map estimates positions from timing, and replays always have exact positions. Tokens last about a week.")
            }
            Section("Or paste a token") {
                TextField("login-session cookie or subscription token", text: $pasted, axis: .vertical)
                    .font(.caption.monospaced()).lineLimit(3)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Save token") {
                    if let t = Self.subscriptionToken(from: pasted) { settings.f1tvToken = t; pasted = "" }
                }
                .disabled(Self.subscriptionToken(from: pasted) == nil)
            }
        }
        .navigationTitle("F1 TV")
        .sheet(isPresented: $showWeb) {
            NavigationStack {
                F1LoginWebView { token in
                    settings.f1tvToken = token
                    showWeb = false
                }
                .navigationTitle("Sign in")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { showWeb = false } } }
            }
        }
    }

    /// Accepts the raw `login-session` cookie (URL-encoded JSON) or a bare JWT.
    static func subscriptionToken(from text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        if t.split(separator: ".").count == 3, !t.contains("{") { return t }
        let decoded = t.removingPercentEncoding ?? t
        return JSONValue.parse(decoded)?["data"]["subscriptionToken"].string
    }
}

struct F1LoginWebView: UIViewRepresentable {
    var onToken: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onToken: onToken) }

    func makeUIView(context: Context) -> WKWebView {
        let web = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        web.navigationDelegate = context.coordinator
        web.load(URLRequest(url: URL(string: "https://account.formula1.com/#/en/login")!))
        context.coordinator.startPolling(web)
        return web
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) { coordinator.timer?.invalidate() }

    final class Coordinator: NSObject, WKNavigationDelegate {
        let onToken: (String) -> Void
        var timer: Timer?
        private var done = false
        init(onToken: @escaping (String) -> Void) { self.onToken = onToken }

        func startPolling(_ web: WKWebView) {
            timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self, weak web] _ in
                guard let self, let web, !self.done else { return }
                web.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
                    guard let c = cookies.first(where: { $0.name == "login-session" }),
                          let token = F1TVLoginView.subscriptionToken(from: c.value) else { return }
                    self.done = true
                    self.timer?.invalidate()
                    DispatchQueue.main.async { self.onToken(token) }
                }
            }
        }
    }
}
