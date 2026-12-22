import SwiftUI

/// Reuse the driver's selection, track renderer and timing sources from the Live and Replay screens.
struct BroadcastMap: View {
    let row: RacingLap.Session
    @ObservedObject var clock: VideoClock
    let feed: String
    @State private var adjustment = 0.0
    private var baseOffset: Double { row.initialOffset(for: feed) }
    private var syncKey: String { "pitwall.sync." + row.id + "." + feed }
    @Environment(LiveTimingStore.self) private var live
    @Environment(AppSettings.self) private var settings
    @Environment(\.scenePhase) private var phase
    @State private var engine: ReplayEngine?
    @State private var selected: String?
    @State private var problem: String?
    @State private var retry = 0
    @State private var showTower = false
    @AppStorage("pitwall.watch.captionAssist") private var autoRead = false
    @AppStorage("pitwall.watch.listen") private var listen = true
    @AppStorage("pitwall.watch.useMicrophone") private var microphone = false
    @State private var earRetry = 0
    @StateObject private var ear = CommentaryEar()
    @State private var captionDriver: String?
    @State private var blind = false
    @State private var noCaptions = false
    @State private var cooling = false
    @State private var automaticOffset: Double?

    var body: some View {
        VStack(spacing: 0) {
            if row.isLive {
                map(live.state)
                Text(live.state.isConnected ? "Live timing · Video may be delayed" : live.state.statusText)
                    .font(.caption).foregroundStyle(Theme.secondaryText).padding(6)
            } else if let problem {
                Text(problem).font(.callout).multilineTextAlignment(.center)
                Button("Retry map") { retry += 1 }.padding()
            } else if let engine, engine.loadingText == nil {
                map(engine.state)
                HStack {
                    Text(automaticOffset == nil ? "Video sync" : "Auto sync").font(.caption.bold())
                    Spacer()
                    Menu {
                        ForEach([-60,-10,-1,1,10,60], id: \.self) { step in
                            Button(String(format: "%+d seconds", step)) { change(adjustment + Double(step)) }
                        }
                        if let total = engine.state.totalLaps, total > 0, total < 500 {
                            Menu("Match start of lap") {
                                ForEach(1...total, id: \.self) { lap in
                                    Button("Lap \(lap)") {
                                        guard let at = engine.lapStart(lap), let origin = row.timestamp else { return }
                                        change(at.timeIntervalSince(origin) - clock.tick.time - baseOffset)
                                    }
                                }
                            }
                        }
                        Button("Reset offset") { change(0) }
                    } label: {
                        Label(String(format: "Adjust %+.0fs", adjustment), systemImage: "slider.horizontal.3")
                    }
                }.font(.subheadline).padding(10).background(Theme.card)
            } else {
                ProgressView(engine?.loadingText ?? "Finding session map…")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
        .task(id: retry) {
            adjustment = UserDefaults.standard.double(forKey: syncKey)
            await load()
            if !Task.isCancelled { follow(force: true) }
        }
        .onChange(of: feed) { _, _ in
            automaticOffset = nil
            captionDriver = nil
            adjustment = UserDefaults.standard.double(forKey: syncKey)
            follow(force: true)
        }
        .onChange(of: clock.tick) { _, _ in follow() }
        .onChange(of: activeDrivers) { _, drivers in engine?.selectedDrivers = drivers }
        .onChange(of: selected) { _, driver in if driver != nil { captionDriver = nil } }
        .task(id: "\(autoRead)-\(feed)") { await readCaptions() }
        .task(id: "\(autoRead)-\(listen)-\(microphone)-\(earRetry)") {
            guard autoRead, listen else { return }
            await ear.run(clock: clock,
                          wanted: { selected == nil && !clock.mapHidden && phase == .active && ProcessInfo.processInfo.thermalState != .critical },
                          microphone: microphone,
                          people: { timing?.drivers.values.map { .init(number: $0.number, name: $0.fullName, team: $0.teamName) } ?? [] })
        }
        .onDisappear { engine?.pause() }
        .onChange(of: phase) { _, value in
            if value == .background { engine?.pause() }
            if value == .active && row.isLive { live.start(token: settings.usableF1TVToken) }
        }
    }

    private func change(_ value: Double) {
        automaticOffset = nil
        adjustment = value
        UserDefaults.standard.set(value, forKey: syncKey)
        follow(force: true)
    }

    private func follow(force: Bool = false) {
        guard let engine, engine.loadingText == nil, problem == nil else { return }
        let tick = clock.tick
        let target = row.mapTime(video: tick.time, offset: (automaticOffset ?? baseOffset) + adjustment,
                                 start: engine.startTime, end: engine.endTime)
        let moving = tick.running && target > engine.startTime && target < engine.endTime
        if !moving && engine.isPlaying { engine.pause() }
        if force || abs(target.timeIntervalSince(engine.currentTime)) > (moving ? 0.8 : 0.1) {
            engine.seek(to: target)
        }
        if moving && !engine.isPlaying { engine.play() }
    }

    private func map(_ state: SessionState) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(state.positionsAreExact ? "GPS" : "Estimated").font(.caption2.bold())
                if let lap = state.currentLap { Text("Lap \(lap)").font(.caption.bold()) }
                Spacer(minLength: 0)
                Button {
                    autoRead.toggle()
                    noCaptions = false
                    if !autoRead { captionDriver = nil }
                } label: {
                    Label(autoLabel, systemImage: autoRead ? "text.viewfinder" : "viewfinder")
                        .foregroundStyle(autoRead ? Theme.green : .secondary)
                        .font(.caption.bold())
                }.accessibilityHint("Highlight drivers from broadcast captions and commentary, on device")
                if autoRead {
                    Menu {
                        Toggle("Listen to commentary", isOn: $listen)
                        Toggle("Use the microphone instead", isOn: $microphone)
                        if ear.status == .blocked {
                            Button("Try direct audio again") {
                                clock.forgetAudioBlocked()
                                clock.engineFailed = false
                                clock.wantsWebEngine = false
                                earRetry += 1
                            }
                        }
                        if ear.status == .denied, let url = URL(string: UIApplication.openSettingsURLString) {
                            Button("Open Settings") { UIApplication.shared.open(url) }
                        }
                    } label: {
                        Image(systemName: listen && ear.status != .denied ? "ear.fill" : "ear")
                            .foregroundStyle(ear.status == .listening ? Theme.green : .secondary)
                            .font(.caption.bold()).frame(width: 28, height: 28)
                    }.accessibilityLabel("Commentary listening")
                }
                Picker("View", selection: $showTower) {
                    Image(systemName: "map").accessibilityLabel("Track map").tag(false)
                    Image(systemName: "list.number").accessibilityLabel("Timing tower").tag(true)
                }.pickerStyle(.segmented).frame(width: 90)
            }.padding(.horizontal, 10).padding(.vertical, 4).background(Theme.card)
            if autoRead, listen, let note = earNote {
                Text(note).font(.caption2).foregroundStyle(Theme.secondaryText)
                    .frame(maxWidth: .infinity).padding(.vertical, 3).background(Theme.card)
            }
            if showTower {
                TimingTowerView(state: state, selected: $selected, wide: false, favoriteCode: settings.favoriteDriverCode)
            } else {
                TrackMapView(state: state, selected: $selected, favoriteCode: settings.favoriteDriverCode,
                             broadcastDrivers: Set(selected == nil ? activeDrivers : [])).clipped()
            }
            ForEach(activeDrivers, id: \.self) { number in
                DriverReadout(state: state, number: number, source: selected != nil ? "PINNED" : captionDriver != nil ? "ON TV" : "MENTIONED") {
                    selected = nil
                    captionDriver = nil
                    ear.clear()
                }
            }
        }
    }

    @MainActor private func load() async {
        if row.isLive { live.start(token: settings.usableF1TVToken); return }
        problem = nil
        engine = nil
        guard let year = row.year else { problem = "No season data for this replay."; return }
        do {
            let sessions = try await OpenF1.sessions(year: year)
            try Task.checkCancellation()
            guard let match = sessions.first(where: { row.matchesTiming(name: $0.session_name, start: $0.start) }) else {
                problem = "No matching map data for this session."
                return
            }
            let replay = ReplayEngine(session: match)
            engine = replay
            await replay.load()
            replay.selectedDrivers = activeDrivers
            guard !Task.isCancelled else { replay.pause(); return }
            if replay.state.errorText != nil || replay.state.circuit == nil {
                problem = "Couldn’t load the track map. Video is still available."
            }
        } catch {
            if !Task.isCancelled { problem = "Couldn’t load timing data." }
        }
    }
}

/// Open the matching video directly from an existing timing screen.
struct SessionVideoButton: View {
    var replay: OpenF1.Session?
    @State private var playing: RacingLap.Session?
    @State private var loading = false
    @State private var message: String?
    var body: some View {
        Button {
            loading = true
            Task { await findVideo() }
        } label: {
            if loading { ProgressView().controlSize(.small) }
            else { Label("Watch", systemImage: "play.tv.fill").font(.caption.bold()) }
        }
        .disabled(loading)
        .fullScreenCover(item: $playing) { RacingLapPlayer(row: $0, showMap: true) }
        .alert("Watch", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") { message = nil }
        } message: { Text(message ?? "") }
    }

    @MainActor private func findVideo() async {
        defer { loading = false }
        do {
            let data = try await RacingLap.fetch(live: replay == nil)
            let primary = try data.available(live: replay == nil)
            let rows = replay == nil ? primary : FreeArchive.merged(primary)
            if let replay {
                playing = rows.first { $0.matchesTiming(name: replay.session_name, start: replay.start) }
                if playing == nil { message = "No English video replay is listed for this session." }
            } else {
                playing = rows.first
                if playing == nil { message = "No English F1 broadcast is live right now." }
            }
        } catch {
            if let replay, let cached = FreeArchive.rows.first(where: {
                $0.matchesTiming(name: replay.session_name, start: replay.start)
            }) { playing = cached }
            else { message = "Couldn’t check coverage. Please try again." }
        }
    }
}

extension BroadcastMap {
    private var timing: SessionState? { row.isLive ? live.state : engine?.state }
    /// A pinned driver, then an on-screen caption, then whoever the commentators named (two for a team).
    private var activeDrivers: [String] {
        if let one = selected ?? captionDriver { return [one] }
        return ear.drivers
    }
    private var autoLabel: String {
        guard autoRead else { return "Auto" }
        if cooling { return "Cooling" }
        if !noCaptions { return "Auto" }
        if ear.status == .listening { return "Listening" }
        return blind ? "No picture" : "No captions"
    }
    private var earNote: String? {
        if ear.status == .listening, clock.audioQuiet { return "No sound in the video yet" }
        return switch ear.status {
        case .headphones: "The microphone can’t hear headphones"
        case .denied: "Tap the ear to allow access in Settings"
        case .blocked: "This player won’t share its sound"
        case .unavailable: "Commentary listening isn’t available right now"
        case .off, .connecting, .listening: nil
        }
    }

    @MainActor private func readCaptions() async {
        captionDriver = nil
        automaticOffset = nil
        guard autoRead else { return }
        var align = CueAlignment()
        var empty = 0
        var lastMatch = Date.distantPast
        var lastVideo = -1.0
        var quiet = false
        var lastLap: Int?
        cooling = false
        while !Task.isCancelled {
            let power = ProcessInfo.processInfo
            let wait = ScanPace.seconds(quiet: quiet, lowPower: power.isLowPowerModeEnabled, heat: power.thermalState.rawValue)
            if cooling != (wait == nil) { cooling = wait == nil }
            if wait == nil { captionDriver = nil }
            do { try await Task.sleep(for: .seconds(wait ?? 20)) } catch { return }
            guard wait != nil, phase == .active, clock.tick.running, !clock.mapHidden, let state = timing else { continue }
            // A pinned driver ignores captions, and a live or hand-adjusted map ignores the lap clock.
            if selected != nil && (row.isLive || adjustment != 0) { continue }
            let video = clock.tick.time
            if !row.isLive && (video < lastVideo || video-lastVideo > 6) {
                captionDriver = nil
                align = CueAlignment()
            }
            lastVideo = video
            let began = Date()
            let cue = await CaptionReader.read(clock)
            if blind != CaptionReader.blind {
                blind = CaptionReader.blind
                AppLog.add("captions", blind ? "Picture came back black" : "Picture readable")
            }
            PowerLog.shared.scanned(seconds: Date().timeIntervalSince(began))
            guard !Task.isCancelled, abs(clock.tick.time-video) < 5 else { continue }
            if let cue, !cue.caption.isEmpty || cue.remaining != nil || cue.lap != nil {
                empty = 0
                let seen = cue.driver(in: state.drivers.mapValues(\.fullName))
                quiet = (seen == nil || seen == captionDriver) && cue.lap == lastLap
                    && (cue.remaining == nil || automaticOffset != nil)
                lastLap = cue.lap
                if let number = seen, selected == nil {
                    if captionDriver != number {
                        AppLog.add("captions", "\(state.drivers[number]?.fullName ?? number) on screen (read \"\(cue.caption.prefix(60))\")")
                    }
                    captionDriver = number
                    lastMatch = Date()
                }
                if let engine, let origin = row.timestamp, engine.loadingText == nil,
                   let offset = align.correction(cue, video: video, practice: row.type?.hasPrefix("fp") == true,
                       lapTime: { engine.lapStart($0)?.timeIntervalSince(origin) }),
                   abs(offset) < 5400, adjustment == 0,
                   abs(offset - (automaticOffset ?? baseOffset)) > 2 {
                    automaticOffset = offset
                    follow(force: true)
                }
            } else { empty += 1 }
            if Date().timeIntervalSince(lastMatch) > 8 { captionDriver = nil }
            if empty >= 8 {
                noCaptions = true
                do { try await Task.sleep(for: .seconds(10)) } catch { return }
            } else { noCaptions = false }
        }
    }
}
