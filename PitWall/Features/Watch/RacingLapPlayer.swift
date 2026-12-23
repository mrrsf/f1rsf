import SwiftUI
import WebKit
import SafariServices

private extension EdgeInsets {
    var sides: EdgeInsets { EdgeInsets(top: 0, leading: leading, bottom: 0, trailing: trailing) }
}

struct RacingLapPlayer: View {
    let row: RacingLap.Session
    @AppStorage("pitwall.player.showMap") private var showMap = true
    @AppStorage("pitwall.player.floatingMap") private var floating = true
    @State private var dragDown: CGFloat = 0
    @State private var immersive = false
    @State private var chrome = true
    @State private var fill = false
    let forceMap: Bool
    /// Shrunk to the small window: just the video and the floating map.
    let mini: Bool
    @AppStorage("pitwall.player.autoPip") private var autoPip = true
    @AppStorage("pitwall.player.liveActivity") private var liveActivity = true
    @AppStorage("pitwall.player.mapWindow") private var mixMap = true
    @GestureState private var holding = false
    @State private var rateBeforeHold = 1.0
    init(row: RacingLap.Session, showMap: Bool = false, mini: Bool = false) {
        self.row = row
        self.mini = mini
        forceMap = showMap
    }
    @StateObject private var clock = VideoClock()
    @State private var selection: Int?
    @State private var backup = 0
    @State private var attempt = 0
    @State private var loading = true
    @State private var failed = false
    @State private var failureTitle: String?
    @State private var browserRequired = false
    @State private var webOnly = false
    @State private var resumeTime = 0.0
    @State private var nativeRetried = false
    @State private var showSafari = false
    @State private var restoreAt = 0.0
    @State private var skipped: Double?
    @State private var savedAt = 0.0
    @Environment(\.openURL) private var openURL

    private var swipes: Bool { autoPip && clock.canFloat && armed }
    @State private var armed = true

    private var directReplay: URL? {
        guard players.indices.contains(backup), RacingLap.japanMP4.contains(players[backup].absoluteString) else { return nil }
        return players[backup]
    }

    private func nextMirror() {
        if clock.tick.time > 0 { resumeTime = clock.tick.time }
        backup = (backup + 1) % players.count
        reset()
    }

    private var browserURL: URL? {
        guard players.indices.contains(backup), players[backup].host == "vidsonic.net" else { return nil }
        return players[backup]
    }
    @State private var tried: Set<Int> = []

    private var feeds: [RacingLap.Feed] { row.choices() }
    private var index: Int { selection ?? feeds.firstIndex { $0.name.lowercased().replacingOccurrences(of: " ", with: "").hasPrefix("f1tv") } ?? 0 }
    private var players: [URL] { feeds.indices.contains(index) ? feeds[index].players : [] }

    private func rotate(_ portrait: Bool) {
        guard let scene = UIApplication.shared.connectedScenes.first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene else { return }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: portrait ? .portrait : .landscapeRight)) { _ in }
    }

    private func shrink() {
        if immersive { immersive = false; rotate(true) }
        dragDown = 0
        PlayerHub.shared.shrink()
    }

    private func close() {
        if immersive { rotate(true) }
        PlayerHub.shared.close()
    }

    private var header: some View {
        HStack(spacing: 4) {
            Button { shrink() } label: { Image(systemName: "chevron.down").frame(width: 38, height: 44) }
                .accessibilityLabel("Shrink to a small window")
            VStack(spacing: 2) {
                Capsule().fill(.white.opacity(0.35)).frame(width: 32, height: 4)
                Text(row.weekend.replacingOccurrences(of: " Grand Prix", with: ""))
                    .font(.subheadline.bold()).lineLimit(1)
                Text(row.session + (feeds.indices.contains(index) ? " · " + feeds[index].name : "")).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }.frame(maxWidth: .infinity)
            Button { showMap.toggle() } label: {
                Image(systemName: showMap ? "map.fill" : "map").frame(width: 38, height: 44)
            }.accessibilityLabel(showMap ? "Hide map" : "Map")
            AirPlayButton().frame(width: 38, height: 44)
            Button {
                chrome = true
                immersive = true
                rotate(false)
            } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right").frame(width: 38, height: 44)
            }.accessibilityLabel("Full screen")
            Menu {
                ForEach(feeds.indices, id: \.self) { i in
                    Button { choose(i) } label: {
                        Label(feeds[i].name, systemImage: index == i ? "checkmark" : "waveform")
                    }
                }
                if players.count > 1 {
                    Button("Switch server") {
                        if directReplay != nil { nextMirror() }
                        else { backup = (backup + 1) % players.count; reset() }
                    }
                }
                if browserURL != nil {
                    Button(webOnly ? "Retry native video" : "Use embedded player") {
                        resumeTime = clock.tick.time
                        nativeRetried = false
                        webOnly.toggle()
                        reset()
                    }
                    Button("Browser options") { useBrowser() }
                }
                Toggle("Small window when I swipe out", isOn: $autoPip)
                if autoPip { Toggle("Include the map in it", isOn: $mixMap) }
                Toggle("Lock Screen and Dynamic Island", isOn: $liveActivity)
                if !row.isLive { Button("Start from the beginning") { clock.send("seek", 0) } }
                Button("Reload video") {
                    if directReplay != nil {
                        if clock.tick.time > 0 { resumeTime = clock.tick.time }
                        backup = 0
                    } else if browserURL != nil { resumeTime = clock.tick.time; nativeRetried = false }
                    tried = []
                    reset()
                }
            } label: { Image(systemName: "ellipsis.circle").frame(width: 38, height: 44) }
                .accessibilityLabel("Feed")
            Button { close() } label: { Image(systemName: "xmark").frame(width: 34, height: 44) }.accessibilityLabel("Close video")
        }
        .font(.title3).padding(.horizontal, 6).contentShape(Rectangle())
        .simultaneousGesture(DragGesture(minimumDistance: 15)
            .onChanged { dragDown = max(0, $0.translation.height) }
            .onEnded { v in
                if v.translation.height > 115 { shrink() }
                else { withAnimation(.snappy) { dragDown = 0 } }
            })
    }

    /// The race gets the width. The map floats over it when there's room for a strip underneath (the Duo's inner
    /// screen), sits beside it in landscape, and sits under it in portrait.
    /// `glass` is the whole screen. In landscape the video uses all of it, including beside the camera; `safe` is the part
    /// clear of the camera and corners, where buttons and text stay.
    private func arrange(_ glass: CGSize, safe: CGRect, controls: Bool) -> (video: CGRect, map: RacePlacement, canFloat: Bool) {
        let w = glass.width, h = glass.height, full = w * 9 / 16
        guard w > 1, h > 1 else { return (.zero, RacePlacement(map: .zero), false) }
        if mini && showMap {
            let video = CGRect(origin: .zero, size: glass)
            return (video, RacePlacement(map: video, strip: CGRect(x: 0, y: h, width: w, height: 0)), false)
        }
        guard showMap else {
            let room = w > h ? CGRect(origin: .zero, size: glass) : safe, width = min(room.width, room.height * 16 / 9)
            return (CGRect(x: room.midX - width / 2, y: room.midY - width * 9 / 32, width: width, height: width * 9 / 16),
                    RacePlacement(map: room), false)
        }
        if w <= h {
            let top = min(safe.width * 9 / 16, safe.height * 0.6)
            return (CGRect(x: safe.minX, y: safe.minY, width: safe.width, height: top),
                    RacePlacement(map: CGRect(x: safe.minX, y: safe.minY + top, width: safe.width, height: safe.height - top)), false)
        }
        let tall = min(full, h - 86), canFloat = tall >= full * 0.9
        if canFloat && floating {
            let width = tall * 16 / 9, video = CGRect(x: (w - width) / 2, y: 0, width: width, height: tall)
            // The map keeps clear of the camera and clock. The video still runs behind them.
            let left = max(video.minX, safe.minX), right = min(video.maxX, safe.maxX)
            let room = right - left > 200 ? CGRect(x: left, y: 0, width: right - left, height: tall) : video
            return (video, RacePlacement(map: room, strip: CGRect(x: 0, y: tall, width: w, height: h - tall), controls: controls, movable: !immersive), true)
        }
        let width = min(w * 0.68, h * 16 / 9, safe.maxX - 210), height = width * 9 / 16
        return (CGRect(x: 0, y: (h - height) / 2, width: width, height: height),
                RacePlacement(map: CGRect(x: width, y: safe.minY, width: safe.maxX - width, height: safe.height)), canFloat)
    }

    var body: some View {
        GeometryReader { geo in
            let side = geo.size.width > geo.size.height
            let insets = mini ? EdgeInsets() : geo.safeAreaInsets
            let glass = CGSize(width: geo.size.width + insets.leading + insets.trailing, height: geo.size.height + insets.top + insets.bottom)
            let safe = CGRect(x: insets.leading, y: insets.top, width: geo.size.width, height: geo.size.height)
            let controls = !mini && (chrome || !clock.tick.running || !clock.ready)
            let plan = arrange(glass, safe: safe, controls: controls)
            let box = immersive ? CGRect(origin: .zero, size: glass) : plan.video
            // Buttons over the video keep clear of the camera and corners.
            let clear = EdgeInsets(top: max(0, safe.minY - box.minY), leading: max(0, safe.minX - box.minX),
                                   bottom: max(0, box.maxY - safe.maxY), trailing: max(0, box.maxX - safe.maxX))
            let canvasWidth = box.width, canvasHeight = box.height
            let zoom = immersive && fill && clock.ready && canvasWidth > 0 && canvasHeight > 0 ? max(canvasWidth / canvasHeight * 9 / 16, canvasHeight / canvasWidth * 16 / 9) : 1
            ZStack(alignment: .topLeading) {
                Color.clear
                picture
                    .frame(width: canvasWidth, height: canvasHeight)
                    .scaleEffect(zoom)
                    .frame(width: canvasWidth, height: canvasHeight)
                    .clipped()
                    .overlay {
                        if clock.ready && clock.tick.running {
                            Color.clear.contentShape(Rectangle())
                                .gesture(SpatialTapGesture(count: 2).onEnded { skip($0.location.x < box.width / 2 ? -10 : 10) }
                                    .exclusively(before: TapGesture().onEnded { withAnimation(.easeOut(duration: 0.2)) { chrome.toggle() } }))
                                .simultaneousGesture(LongPressGesture(minimumDuration: 0.4).sequenced(before: DragGesture(minimumDistance: 0))
                                    .updating($holding) { value, state, _ in if case .second(true, _) = value { state = true } })
                        }
                    }
                    .overlay(alignment: .top) {
                        if !mini && (holding || clock.rate != 1) {
                            Label(VideoClock.label(clock.rate) + (clock.rate > 2 ? " · no sound" : ""), systemImage: "forward.fill")
                                .font(.caption.bold()).padding(.horizontal, 10).padding(.vertical, 6)
                                .background(.black.opacity(0.55), in: Capsule()).padding(.top, controls ? 54 : 10).allowsHitTesting(false)
                        }
                    }
                    .overlay(alignment: (skipped ?? 0) < 0 ? .leading : .trailing) {
                        if let skipped {
                            Label("10s", systemImage: skipped < 0 ? "gobackward" : "goforward").font(.headline)
                                .padding(14).background(.black.opacity(0.5), in: Capsule()).padding(30)
                                .transition(.opacity).allowsHitTesting(false)
                        }
                    }
                    .offset(x: box.minX, y: box.minY)
                if showMap {
                    BroadcastMap(place: plan.map, canFloat: plan.canFloat, floating: $floating,
                                 row: row, clock: clock, feed: feeds.indices.contains(index) ? feeds[index].name : "")
                        .frame(width: glass.width, height: glass.height)
                        .opacity(immersive ? 0 : 1).allowsHitTesting(!immersive).accessibilityHidden(immersive)
                }
                // Faded rather than removed, so an open menu isn't closed when the controls hide.
                VStack(spacing: 0) {
                    if immersive {
                        HStack {
                            Button {
                                immersive = false
                                rotate(true)
                            } label: {
                                Image(systemName: "arrow.down.right.and.arrow.up.left").padding(12).background(.ultraThinMaterial, in: Circle())
                            }.accessibilityLabel("Exit full screen")
                            Spacer()
                            Button { fill.toggle() } label: {
                                Label(fill ? "Fit" : "Fill", systemImage: fill ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                                    .font(.subheadline.bold()).padding(12).background(.ultraThinMaterial, in: Capsule())
                            }
                        }.padding(8).padding(clear.sides).padding(.top, clear.top)
                    } else {
                        header.padding(clear.sides).padding(.top, clear.top).background(Color.black.opacity(0.55))
                    }
                    Spacer(minLength: 0).allowsHitTesting(false)
                    TransportBar(clock: clock, live: row.isLive, overlay: true, room: EdgeInsets(top: 0, leading: clear.leading, bottom: clear.bottom, trailing: clear.trailing))
                }
                .frame(width: box.width, height: box.height)
                .opacity(controls ? 1 : 0).allowsHitTesting(controls).accessibilityHidden(!controls)
                .offset(x: box.minX, y: box.minY)
            }
            .frame(width: glass.width, height: glass.height)
            .offset(x: -insets.leading, y: -insets.top)
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .statusBarHidden(side && !mini)
            // Hiding the Home bar would stop the swipe reaching Pit Wall first.
            .persistentSystemOverlays(side && !mini && !swipes ? .hidden : .automatic)
        }
        .task(id: "\(immersive)-\(chrome)-\(clock.tick.running)-\(clock.qualityOpen)-\(clock.scrubbing)") {
            guard chrome, clock.tick.running, !clock.qualityOpen, !clock.scrubbing else { return }
            do { try await Task.sleep(for: .seconds(4)) } catch { return }
            withAnimation(.easeOut(duration: 0.3)) { chrome = false }
        }
        .offset(y: dragDown)
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .tint(.white)
        .fullScreenCover(isPresented: $showSafari) {
            if let url = browserURL {
                ReplayBrowser(url: url, presented: $showSafari).ignoresSafeArea()
            }
        }
        .onDisappear { if clock.native != nil { clock.reset() } }
        .onChange(of: holding) { _, down in
            guard !row.isLive else { return }
            if down { rateBeforeHold = clock.rate; clock.setRate(2) } else { clock.setRate(rateBeforeHold) }
        }
        // iOS won't open its small window once the app is closing, so take the swipe first, open it, then leave.
        .defersSystemGestures(on: swipes ? .bottom : [])
        .background(SwipeAway(enabled: swipes) { clock.float(from: "swipe") })
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in clock.willLeave(armed: swipes) }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            clock.returnToApp()
            // Off and on again, or iOS can keep the next swipe for itself.
            armed = false
            Task { @MainActor in try? await Task.sleep(for: .milliseconds(300)); armed = true }
        }
        .onAppear {
            PlayerHub.shared.clock = clock
            if forceMap { showMap = true }
            restoreAt = savedPosition
            if directReplay != nil { resumeTime = savedPosition }
        }
        .onChange(of: immersive) { _, hidden in clock.mapHidden = hidden }
        .onChange(of: clock.audioLost) { _, lost in
            guard lost, clock.native == nil else { return }
            let position = row.isLive ? 0 : clock.tick.time
            reset()
            restoreAt = position
        }
        .onChange(of: clock.tick) { _, tick in
            remember(tick)
            guard restoreAt > 0, clock.native == nil, tick.running, tick.duration > restoreAt else { return }
            let target = restoreAt
            restoreAt = 0
            if abs(tick.time - target) > 3 { clock.send("seek", target) }
        }
        .task { await PowerLog.shared.watch(row.weekend + " · " + row.session, clock: clock) }
    }

    private var picture: some View {
        ZStack {
            Color.black
            if let player = clock.native {
                ReplaySurface(player: player, clock: clock)
                    .task(id: ObjectIdentifier(player)) {
                        let ok = await clock.observeReplay(player)
                        guard !Task.isCancelled, clock.native === player, !ok else { return }
                        if clock.tick.time > 0 { resumeTime = clock.tick.time }
                        if directReplay != nil {
                            if backup + 1 < players.count {
                                AppLog.add("video", "Switching Suzuka mirror at \(Int(resumeTime))s")
                                nextMirror()
                            } else {
                                clock.reset()
                                failed = true
                            }
                        } else if let reason = clock.startupFailure {
                            failureTitle = reason
                            clock.reset()
                            failed = true
                        } else if !nativeRetried {
                            nativeRetried = true
                            AppLog.add("video", "Refreshing native replay at \(Int(resumeTime))s")
                            reset()
                        } else if resumeTime > 0 {
                            clock.reset()
                            failed = true
                        } else {
                            AppLog.add("video", "Falling back to embedded player")
                            webOnly = true
                            reset()
                        }
                    }
                if clock.tick.buffering {
                    VStack(spacing: 8) {
                        ProgressView()
                        Text(clock.videoStage).font(.caption)
                        if player.currentItem == nil || directReplay != nil {
                            StartupElapsed().id(clock.videoStage)
                        }
                        if directReplay != nil {
                            Button("Switch server") { nextMirror() }.font(.caption)
                        } else {
                            Button("Use embedded player") {
                                resumeTime = clock.tick.time
                                webOnly = true
                                reset()
                            }.font(.caption)
                        }
                    }
                }
                else if !clock.tick.running {
                    Button { clock.send("play") } label: {
                        Image(systemName: "play.circle.fill").font(.system(size: 48))
                            .background(.black.opacity(0.45), in: Circle())
                    }.accessibilityLabel("Play video")
                }
            } else if let direct = directReplay {
                if failed {
                    VStack(spacing: 10) {
                        Text("Sky Sports replay interrupted").font(.headline)
                        Button(resumeTime > 0 ? "Resume" : "Try again") { backup = 0; reset() }
                        if let other = feeds.indices.first(where: { $0 != index }) {
                            Button("Try \(feeds[other].name) from start") { choose(other) }.font(.footnote)
                        }
                    }
                } else {
                    ProgressView().task(id: attempt) {
                        guard !Task.isCancelled, directReplay == direct, clock.native == nil else { return }
                        loading = false
                        clock.startReplay(direct, at: resumeTime)
                    }
                }
            } else if let url = browserURL, browserRequired || failed {
                ScrollView {
                    VStack(spacing: 10) {
                        Text(browserRequired ? "Watch in Safari" : (failureTitle ?? "Replay interrupted")).font(.headline)
                        if failureTitle != nil {
                            Button("Retry native video") {
                                nativeRetried = false
                                webOnly = false
                                reset()
                            }.buttonStyle(.borderedProminent).tint(.blue)
                            Button("Use embedded player") { webOnly = true; reset() }.font(.footnote)
                        }
                        Text("Safari may show ads and will pause map sync.")
                            .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        Button("Open in Safari") { showSafari = true }.buttonStyle(.borderedProminent).tint(.blue)
                        Button("Open in default browser") { openURL(url) }.font(.footnote)
                        if failureTitle == nil {
                            Button(resumeTime > 0 ? "Resume in player" : "Retry in player") {
                                nativeRetried = false
                                webOnly = false
                                reset()
                            }.font(.footnote)
                        }
                    }.padding(12).frame(maxWidth: .infinity)
                }
            } else if players.indices.contains(backup), !failed {
                let token = attempt
                let tapToStart = ["ok.ru", "vidsonic.net"].contains(players[backup].host ?? "")
                let external = players[backup].host != "weellz.live"
                LapFrame(url: players[backup], clock: clock, onPlaylist: { url in
                    guard token == attempt, browserURL != nil, !webOnly, !failed,
                          clock.native == nil, clock.tick.time < 1 else { return }
                    attempt += 1
                    loading = false
                    clock.startReplay(url, at: resumeTime)
                }, blocked: {
                    guard token == attempt, browserURL != nil else { return }
                    useBrowser()
                }) { success in
                    guard attempt == token, !failed else { return }
                    if success { if loading { loading = false } } else { advance() }
                }
                .allowsHitTesting(external && !clock.ready)
                .id(token)
                .task(id: token) {
                    do { try await Task.sleep(for: .seconds(tapToStart ? 90 : 25)) } catch { return }
                    if loading && attempt == token {
                        AppLog.add("video", "Embed timed out")
                        advance()
                    }
                }
                if loading && tapToStart {
                    VStack { Spacer(); Text("Tap the video to start").font(.caption.bold())
                        .padding(8).background(.black.opacity(0.7), in: Capsule()).padding(6) }
                        .allowsHitTesting(false)
                } else if loading || clock.tick.buffering { ProgressView().allowsHitTesting(false) }
                else if !clock.tick.running {
                    Button { clock.send("play") } label: {
                        Image(systemName: "play.circle.fill").font(.system(size: 48))
                            .background(.black.opacity(0.45), in: Circle())
                    }.accessibilityLabel("Play video")
                }
            } else {
                VStack {
                    Text("Player unavailable").font(.headline)
                    if feeds.count > 1 { Text("Choose another feed from the menu.").font(.caption).foregroundStyle(.secondary) }
                    Button("Try again") { tried = []; backup = 0; reset() }.buttonStyle(.bordered)
                }
            }
        }
    }

    private func useBrowser() {
        // Retire the previous WebView and its timer before offering a browser.
        attempt += 1
        clock.reset()
        browserRequired = true
        loading = false
        if immersive { immersive = false; rotate(true) }
    }

    /// Double tap either side of the video.
    private func skip(_ seconds: Double) {
        guard !row.isLive, clock.tick.duration > 0 else { return }
        clock.send("seek", min(clock.tick.duration, max(0, clock.tick.time + seconds)))
        withAnimation { skipped = seconds }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600))
            withAnimation { skipped = nil }
        }
    }

    /// Where he got to in this recording.
    private var positionKey: String { "pitwall.position." + row.id + "." + (feeds.indices.contains(index) ? feeds[index].name : "") }
    private var savedPosition: Double { row.isLive ? 0 : UserDefaults.standard.double(forKey: positionKey) }
    private func remember(_ tick: VideoClock.Tick) {
        guard !row.isLive, restoreAt == 0, tick.running, tick.time > 60, abs(tick.time - savedAt) > 10 else { return }
        savedAt = tick.time
        if tick.duration > 0 && tick.time > tick.duration - 120 { UserDefaults.standard.removeObject(forKey: positionKey) }
        else { UserDefaults.standard.set(tick.time, forKey: positionKey) }
    }

    private func choose(_ i: Int) {
        guard feeds.indices.contains(i) else { return }
        selection = i
        resumeTime = 0
        nativeRetried = false
        webOnly = false
        tried = []
        backup = 0
        reset()
        restoreAt = savedPosition
    }
    private func reset() {
        restoreAt = 0
        failureTitle = nil
        browserRequired = false
        clock.reset()
        loading = true
        failed = false
        attempt += 1
    }
    private func advance() {
        if clock.webEngine && clock.tick.time < 1 {
            AppLog.add("commentary", "The page's own engine didn't start, going back to Apple's player")
            let position = restoreAt
            clock.engineFailed = true
            reset()
            clock.audioBlocked = true
            restoreAt = position
            return
        }
        if !row.isLive && clock.tick.time > 30 {
            // Recordings may have different pre-roll. Do not silently jump to another recording mid-race.
            failed = true
            loading = false
            return
        }
        if backup + 1 < players.count { backup += 1; reset() }
        else {
            tried.insert(index)
            // Only automatically switch between known/expected English feeds.
            if let next = feeds.indices.first(where: { !tried.contains($0) && feeds[$0].language == "en" }) {
                selection = next
                backup = 0
                reset()
            } else { failed = true; loading = false }
        }
    }
}

private struct StartupElapsed: View {
    @State private var start = Date()
    var body: some View {
        TimelineView(.periodic(from: start, by: 1)) { context in
            let elapsed = max(0, Int(context.date.timeIntervalSince(start)))
            if elapsed >= 5 {
                Text("Waiting for video host · \(elapsed)s")
                    .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
    }
}

private struct ReplayBrowser: UIViewControllerRepresentable {
    let url: URL
    @Binding var presented: Bool
    func makeCoordinator() -> Coordinator { Coordinator($presented) }
    func makeUIViewController(context: Context) -> SFSafariViewController {
        let browser = SFSafariViewController(url: url)
        browser.delegate = context.coordinator
        browser.dismissButtonStyle = .done
        return browser
    }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
    final class Coordinator: NSObject, SFSafariViewControllerDelegate {
        let presented: Binding<Bool>
        init(_ presented: Binding<Bool>) { self.presented = presented }
        func safariViewControllerDidFinish(_ controller: SFSafariViewController) {
            presented.wrappedValue = false
        }
    }
}

private struct LapFrame: UIViewRepresentable {
    let url: URL
    let clock: VideoClock
    let onPlaylist: (URL) -> Void
    let blocked: () -> Void
    let result: (Bool) -> Void

    func makeCoordinator() -> Delegate { Delegate(result, clock, url.host ?? "", blocked, onPlaylist) }
    func makeUIView(context: Context) -> WKWebView {
        AppLog.add("video", "Opening \(url.host ?? "unknown")")
        let config = WKWebViewConfiguration()
        if url.host == "vidsonic.net" {
            config.defaultWebpagePreferences.preferredContentMode = .desktop
        }
        config.websiteDataStore = .nonPersistent()
        config.allowsInlineMediaPlayback = true
        config.allowsAirPlayForMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        config.preferences.isElementFullscreenEnabled = true
        config.mediaTypesRequiringUserActionForPlayback = []
        // Direct commentary needs the page's own engine. Otherwise leave Apple's player alone, since it supports AirPlay.
        let defaults = UserDefaults.standard
        let auto = defaults.bool(forKey: "pitwall.watch.captionAssist") && !defaults.bool(forKey: "pitwall.watch.useMicrophone")
            && defaults.object(forKey: "pitwall.watch.listen") as? Bool != false
        clock.webEngine = PlayerAudio.engineHosts.contains(url.host ?? "") && !clock.engineFailed && (auto || clock.wantsWebEngine)
        if clock.webEngine {
            config.userContentController.addUserScript(WKUserScript(source: PlayerAudio.engineScript, injectionTime: .atDocumentStart, forMainFrameOnly: false))
            config.userContentController.addUserScript(WKUserScript(source: PipMix.script, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        }
        config.userContentController.addUserScript(WKUserScript(source: VideoClock.script, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        config.userContentController.add(context.coordinator, name: "pitClock")
        config.userContentController.addUserScript(WKUserScript(source: PlayerAudio.script, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        config.userContentController.add(context.coordinator, name: "pitAudio")
        let web = WKWebView(frame: .zero, configuration: config)
        // The content-mode preference alone may retain the mobile identity on compact screens.
        // Use a consistent desktop WebKit profile only for the isolated Suzuka embed.
        if url.host == "vidsonic.net" {
            web.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15) AppleWebKit/605.1.15 (KHTML, like Gecko)"
        }
        web.navigationDelegate = context.coordinator
        web.scrollView.isScrollEnabled = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.isOpaque = false
        web.backgroundColor = .black
        let src = url.absoluteString.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;").replacingOccurrences(of: "<", with: "&lt;")
        let isolated = url.host == "vidsonic.net"
        let rules = isolated ? """
        [
          {"trigger":{"url-filter":".*","resource-type":["script","image","style-sheet","font","document"]},"action":{"type":"block"}},
          {"trigger":{"url-filter":"^https://vidsonic[.]net/"},"action":{"type":"ignore-previous-rules"}},
          {"trigger":{"url-filter":"^https://cdn[.]jsdelivr[.]net/"},"action":{"type":"ignore-previous-rules"}},
          {"trigger":{"url-filter":"^https://plausible[.]vidsonic[.]net/js/","resource-type":["script"]},"action":{"type":"ignore-previous-rules"}},
          {"trigger":{"url-filter":"^https://static[.]cloudflareinsights[.]com/beacon","resource-type":["script"]},"action":{"type":"ignore-previous-rules"}},
          {"trigger":{"url-filter":"^https://com[.]rsf[.]pitwall/"},"action":{"type":"ignore-previous-rules"}}
        ]
        """ : """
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
            "trigger": { "url-filter": "^https://ok[.]ru/" },
            "action": { "type": "ignore-previous-rules" }
          },
          {
            "trigger": { "url-filter": "^https://st-ok[.]cdn-vk[.]ru/" },
            "action": { "type": "ignore-previous-rules" }
          },
          {
            "trigger": { "url-filter": "^https://st[.]okcdn[.]ru/" },
            "action": { "type": "ignore-previous-rules" }
          },
          {
            "trigger": { "url-filter": "^https://hakunamatata5[.]org/" },
            "action": { "type": "ignore-previous-rules" }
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
        let limits = isolated ? "sandbox=\"allow-scripts allow-same-origin allow-presentation\"" : ""
        let html = """
        <!doctype html><meta name="viewport" content="width=device-width, initial-scale=1">
        <style>body,iframe{background:black;margin:0;border:0;width:100%;height:100%;position:absolute;inset:0;overflow:hidden}</style>
        <iframe \(limits) src="\(src)" allowfullscreen allow="autoplay; fullscreen; encrypted-media; picture-in-picture"></iframe>
        """
        let delegate = context.coordinator
        WKContentRuleListStore.default().compileContentRuleList(forIdentifier: isolated ? "pit-isolated-v1" : "pit-safe-v3", encodedContentRuleList: rules) { [weak web, weak delegate] list, _ in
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
        web.configuration.userContentController.removeScriptMessageHandler(forName: "pitAudio")
        web.navigationDelegate = nil
        web.stopLoading()
        web.pauseAllMediaPlayback()
    }

    @MainActor final class Delegate: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        let clock: VideoClock
        let result: (Bool) -> Void
        private var started = false
        private let host: String
        private let blocked: () -> Void
        private let onPlaylist: (URL) -> Void
        init(_ result: @escaping (Bool) -> Void, _ clock: VideoClock, _ host: String, _ blocked: @escaping () -> Void, _ onPlaylist: @escaping (URL) -> Void) {
            self.onPlaylist = onPlaylist
            self.blocked = blocked
            self.result = result; self.clock = clock; self.host = host
        }
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.securityOrigin.host == host,
                  let web = message.webView, web.navigationDelegate === self else { return }
            guard clock.native == nil else { return }
            if message.name == "pitAudio" {
                guard clock.web === web, let body = message.body as? [String: Any] else { return }
                if let pcm = body["pcm"] as? String { clock.onAudio?(pcm) }
                else if let problem = body["problem"] as? String { AppLog.add("commentary", "Audio problem: \(problem.prefix(80))") }
                else if let quiet = body["quiet"] as? Bool, quiet != clock.audioQuiet {
                    clock.audioQuiet = quiet
                    AppLog.add("commentary", quiet ? "Connected, but the recording is silent so far" : "Hearing the recording")
                }
                return
            }
            if host == "vidsonic.net", let payload = message.body as? [String: String],
               let value = payload["playlist"], let candidate = RacingLap.suzukaPlaylist(value) {
                onPlaylist(candidate)
                return
            }
            if host == "vidsonic.net", message.body as? String == "browserRequired" {
                AppLog.add("video", "Browser restriction detected")
                blocked()
                return
            }
            guard let a = message.body as? [NSNumber], a.count == 6,
                  (0...604800).contains(a[0].doubleValue), (0...604800).contains(a[1].doubleValue) else { return }
            if a[5].boolValue { AppLog.add("video", "Embed media failure"); result(false); return }
            clock.frame = message.frameInfo
            clock.web = web
            if !clock.ready { AppLog.add("video", "Embed clock connected"); clock.ready = true }
            result(true)
            clock.tick = .init(time: a[0].doubleValue, duration: a[1].doubleValue, running: a[2].boolValue, buffering: a[3].boolValue, muted: a[4].boolValue)
        }
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let frame = action.targetFrame else { decisionHandler(.cancel); return }
            if !frame.isMainFrame && (action.request.url?.host != host || action.request.url?.scheme != "https" ||
                                      action.navigationType == .linkActivated) { decisionHandler(.cancel); return }
            if frame.isMainFrame {
                guard !started else { decisionHandler(.cancel); return }
                started = true
            }
            decisionHandler(.allow)
        }
        func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                     decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
            if let http = response.response as? HTTPURLResponse, http.url?.host == host,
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
