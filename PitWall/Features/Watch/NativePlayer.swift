import SwiftUI
import WebKit
import AVKit

/// Pit Wall's player for official sources (YouTube channels, provider pages such as Plex).
/// It looks and behaves like a native iOS player: full-screen cover, swipe down to close,
/// rotate (or tap the full-screen button) for edge-to-edge video, AirPlay and native controls.
/// YouTube's rules don't allow anything drawn over its player, so controls sit beside or below the video.
struct VideoPlayerSheet: View {
    let provider: VideoProvider
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @StateObject private var playerState = InAppPlayerState()
    @StateObject private var yt = YouTubeBridge()
    @State private var scrubbing: Double?
    @State private var dragDown: CGFloat = 0
    @State private var webChromeHidden = false
    @AppStorage("pitwall.player.showMap") private var showMap = true

    private var source: InAppWebSource {
        switch provider.route {
        case let .providerPage(url): .provider(url)
        case let .youtubePlaylist(id): .youtubeNative(id)
        }
    }
    private var isYouTube: Bool { source.isYouTube }

    var body: some View {
        GeometryReader { geo in
            let landscape = geo.size.width > geo.size.height
            ZStack {
                Color.black.ignoresSafeArea()
                if landscape { landscapeLayout(geo.size) } else { portraitLayout(geo.size) }
                if let error = playerState.errorMessage { errorView(error) }
            }
            .offset(y: dragDown)
            .gesture(DragGesture(minimumDistance: 20)
                .onChanged { v in if v.translation.height > 0 { dragDown = v.translation.height } }
                .onEnded { v in
                    if v.translation.height > 140 { close() } else { withAnimation(.snappy) { dragDown = 0 } }
                }, including: landscape ? .subviews : .all)
            .statusBarHidden(landscape)
            .persistentSystemOverlays(landscape ? .hidden : .automatic)
        }
        .preferredColorScheme(.dark)
        .tint(.white)
    }

    // MARK: Layouts

    private func portraitLayout(_ size: CGSize) -> some View {
        VStack(spacing: 0) {
            topBar
            if showMap {
                // Half and half: video on top, live map / timing below.
                video.frame(width: size.width, height: isYouTube ? size.width * 9 / 16 : size.height * 0.42)
                if isYouTube { controls(compact: false, slim: true).padding(.horizontal, 16).padding(.vertical, 8) }
                OfficialMapPane()
            } else if isYouTube {
                video.frame(width: size.width, height: size.width * 9 / 16)
                controls(compact: false).padding(.horizontal, 20).padding(.top, 14)
                infoCard.padding(20)
                Spacer(minLength: 0)
            } else {
                // Provider pages (e.g. Plex) carry their own player UI, so the page gets the room.
                video
                providerBar
            }
        }
    }

    private func landscapeLayout(_ size: CGSize) -> some View {
        Group {
            if showMap {
                HStack(spacing: 0) {
                    VStack(spacing: 6) {
                        HStack {
                            roundButton("chevron.down") { close() }
                            Spacer()
                            roundButton("map.fill") { withAnimation(.snappy) { showMap = false } }
                        }
                        .padding(.horizontal, 8)
                        if isYouTube {
                            video.aspectRatio(16 / 9, contentMode: .fit)
                            controls(compact: false, slim: true).padding(.horizontal, 10)
                            Spacer(minLength: 0)
                        } else {
                            video
                        }
                    }
                    .frame(width: size.width * 0.56)
                    OfficialMapPane()
                }
            } else if isYouTube {
                // Video as large as possible; native controls live in a side column, never over the video.
                let videoW = min(size.width - 76, size.height * 16 / 9)
                HStack(spacing: 0) {
                    video.frame(width: videoW, height: videoW * 9 / 16)
                    controls(compact: true).frame(width: size.width - videoW)
                }
                .frame(width: size.width, height: size.height)
            } else {
                ZStack(alignment: .topLeading) {
                    video.ignoresSafeArea()
                    if !webChromeHidden {
                        HStack(spacing: 10) {
                            roundButton("chevron.down") { close() }
                            roundButton("arrow.down.right.and.arrow.up.left") { rotate(portrait: true) }
                            roundButton("map") { withAnimation(.snappy) { showMap = true } }
                            roundButton("eye.slash") { withAnimation { webChromeHidden = true } }
                        }
                        .padding(12)
                    }
                }
                .onTapGesture(count: 3) { withAnimation { webChromeHidden = false } }
            }
        }
    }

    // MARK: Pieces

    private var video: some View {
        ZStack {
            InAppWebView(source: source, state: playerState, bridge: isYouTube ? yt : nil)
                .background(.black)
            if playerState.isLoading || (isYouTube && yt.buffering) {
                ProgressView().controlSize(.large).tint(.white).allowsHitTesting(false)
            }
        }
    }

    private var topBar: some View {
        HStack(spacing: 14) {
            Button { close() } label: { Image(systemName: "chevron.down").font(.title3.weight(.semibold)) }
                .frame(width: 44, height: 44)
            Spacer()
            VStack(spacing: 1) {
                Capsule().fill(.white.opacity(0.35)).frame(width: 36, height: 5).padding(.bottom, 4)
                Text(provider.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(provider.content.rawValue).font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            Button { withAnimation(.snappy) { showMap.toggle() } } label: {
                Image(systemName: showMap ? "map.fill" : "map").font(.title3)
            }
            .frame(width: 44, height: 44)
            .accessibilityLabel(showMap ? "Hide map" : "Show map")
            AirPlayButton().frame(width: 44, height: 44)
            Menu {
                Button { playerState.retry() } label: { Label("Reload", systemImage: "arrow.clockwise") }
                Button { openURL(source.fallbackURL) } label: { Label("Open in \(isYouTube ? "YouTube" : provider.name)", systemImage: "arrow.up.right.square") }
            } label: { Image(systemName: "ellipsis.circle").font(.title3) }
                .frame(width: 44, height: 44)
        }
        .padding(.horizontal, 8)
    }

    private var providerBar: some View {
        HStack(spacing: 22) {
            Button { playerState.retry() } label: { Image(systemName: "arrow.clockwise") }
            Spacer()
            Text(provider.healthLabel).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            Spacer()
            Button { rotate(portrait: false) } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }
        }
        .font(.title3)
        .padding(.horizontal, 20).padding(.vertical, 12)
        .background(.ultraThinMaterial)
    }

    @ViewBuilder private func controls(compact: Bool, slim: Bool = false) -> some View {
        let shown = scrubbing ?? yt.time
        let total = max(yt.duration, 1)
        if slim {
            HStack(spacing: 16) {
                Button { yt.skip(-10) } label: { Image(systemName: "gobackward.10") }
                Button { yt.togglePlay() } label: {
                    Image(systemName: yt.playing ? "pause.fill" : "play.fill").font(.title2)
                        .contentTransition(.symbolEffect(.replace))
                }
                Button { yt.skip(10) } label: { Image(systemName: "goforward.10") }
                Slider(value: Binding(get: { shown }, set: { scrubbing = $0 }), in: 0...total,
                       onEditingChanged: { editing in
                           if !editing, let s = scrubbing { yt.seek(to: s); scrubbing = nil }
                       })
                Text(Self.clock(shown)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Button { yt.toggleMute() } label: { Image(systemName: yt.muted ? "speaker.slash.fill" : "speaker.wave.2.fill") }
            }
            .disabled(!yt.ready).opacity(yt.ready ? 1 : 0.4)
        } else if compact {
            VStack(spacing: 22) {
                roundButton("chevron.down") { close() }
                Spacer()
                Button { yt.skip(-10) } label: { Image(systemName: "gobackward.10").font(.title2) }
                Button { yt.togglePlay() } label: {
                    Image(systemName: yt.playing ? "pause.fill" : "play.fill").font(.system(size: 30))
                        .contentTransition(.symbolEffect(.replace))
                }
                Button { yt.skip(10) } label: { Image(systemName: "goforward.10").font(.title2) }
                Text(Self.clock(shown)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                Spacer()
                Button { yt.toggleMute() } label: { Image(systemName: yt.muted ? "speaker.slash.fill" : "speaker.wave.2.fill") }
                Button { withAnimation(.snappy) { showMap = true } } label: { Image(systemName: "map") }
                Button { rotate(portrait: true) } label: { Image(systemName: "arrow.down.right.and.arrow.up.left") }
            }
            .padding(.vertical, 18)
        } else {
            VStack(spacing: 18) {
                VStack(spacing: 4) {
                    Slider(value: Binding(get: { shown }, set: { scrubbing = $0 }), in: 0...total,
                           onEditingChanged: { editing in
                               if !editing, let s = scrubbing { yt.seek(to: s); scrubbing = nil }
                           })
                    HStack {
                        Text(Self.clock(shown))
                        Spacer()
                        Text("-" + Self.clock(max(0, total - shown)))
                    }
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                HStack {
                    Button { yt.toggleMute() } label: {
                        Image(systemName: yt.muted ? "speaker.slash.fill" : "speaker.wave.2.fill").frame(width: 30)
                    }
                    Spacer()
                    Button { yt.previous() } label: { Image(systemName: "backward.end.fill") }
                    Spacer()
                    Button { yt.skip(-10) } label: { Image(systemName: "gobackward.10") }
                    Spacer()
                    Button { yt.togglePlay() } label: {
                        Image(systemName: yt.playing ? "pause.circle.fill" : "play.circle.fill")
                            .font(.system(size: 58)).contentTransition(.symbolEffect(.replace))
                    }
                    Spacer()
                    Button { yt.skip(10) } label: { Image(systemName: "goforward.10") }
                    Spacer()
                    Button { yt.next() } label: { Image(systemName: "forward.end.fill") }
                    Spacer()
                    Button { rotate(portrait: false) } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right").frame(width: 30)
                    }
                }
                .font(.title2)
            }
            .disabled(!yt.ready)
            .opacity(yt.ready ? 1 : 0.4)
        }
    }

    private var infoCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(yt.title.isEmpty ? provider.name : yt.title).font(.headline).lineLimit(3)
            HStack(spacing: 6) {
                Text(provider.name)
                if yt.count > 0 { Text("· \(yt.index + 1) of \(yt.count)") }
            }
            .font(.subheadline).foregroundStyle(.secondary)
            Text(provider.healthLabel).font(.caption).foregroundStyle(.secondary).padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func errorView(_ error: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "wifi.exclamationmark").font(.largeTitle)
            Text("The video didn't load").font(.headline)
            Text(error).font(.caption).multilineTextAlignment(.center).foregroundStyle(.secondary)
            Button("Try again") { playerState.retry() }.buttonStyle(.borderedProminent).tint(Theme.accent)
            Button("Open in \(isYouTube ? "YouTube" : provider.name)") { openURL(source.fallbackURL) }.buttonStyle(.bordered)
            Button("Close") { close() }.font(.subheadline)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black.opacity(0.94))
    }

    private func roundButton(_ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.body.weight(.semibold)).frame(width: 40, height: 40)
                .background(.ultraThinMaterial, in: Circle())
        }
    }

    // MARK: Helpers

    private func close() {
        rotate(portrait: true)
        dismiss()
    }

    private func rotate(portrait: Bool) {
        guard let scene = UIApplication.shared.connectedScenes.first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene else { return }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: portrait ? .portrait : .landscapeRight)) { _ in }
    }

    static func clock(_ t: Double) -> String {
        let s = Int(max(0, t))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
                         : String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// The system AirPlay button.
struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.tintColor = .white
        v.activeTintColor = UIColor(Theme.accent)
        v.prioritizesVideoDevices = true
        return v
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}
