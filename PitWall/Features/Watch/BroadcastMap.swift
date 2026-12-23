import SwiftUI

/// Reuse the driver's selection, track renderer and timing sources from the Live and Replay screens.
/// Where the race view puts its pieces. With a strip, the map floats over the video.
struct RacePlacement: Equatable {
    var map: CGRect
    var strip: CGRect?
    var controls = false
    /// Whether the floating map may be dragged and pinched.
    var movable = false
}

struct BroadcastMap: View {
    let place: RacePlacement
    let canFloat: Bool
    @Binding var floating: Bool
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
    @State private var captionDrivers: [String] = []
    @State private var blind = false
    @State private var noCaptions = false
    @State private var cooling = false
    @State private var automaticOffset: Double?
    @State private var liningUp = false
    @State private var searchCutShort = false
    @State private var returns = 0
    @State private var wasAway = false
    @State private var mapSent = Date.distantPast
    @State private var lineUpFailed = false
    @State private var searchWithVideo = false
    @MainActor private static var tried = Set<String>()
    @AppStorage("pitwall.map.scale") private var mapScale = 0.29
    @State private var resync = 0

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear.allowsHitTesting(false)
            if let strip = place.strip {
                FloatingPanel(area: place.map, controls: place.controls, movable: place.movable, dragAnywhere: !showTower) {
                    if let state = shown { chart(state, floating: true) } else { waiting }
                } options: {
                    Button("Beside the video") { withAnimation(.snappy) { floating = false } }
                }
                .id(returns)   // drawn afresh after coming back, above whatever the small window left behind
                .zIndex(1)
                if strip.height > 0 { stripContent
                    .frame(width: strip.width, height: strip.height, alignment: .top)
                    .background(Theme.background)
                    .offset(x: strip.minX, y: strip.minY) }
            } else {
                panel
                    .frame(width: place.map.width, height: place.map.height)
                    .background(Theme.background)
                    .clipped()
                    .offset(x: place.map.minX, y: place.map.minY)
            }
        }
        .task(id: retry) {
            adjustment = UserDefaults.standard.double(forKey: syncKey)
            automaticOffset = savedOffset
            await load()
            if !Task.isCancelled { follow(force: true) }
        }
        .onChange(of: feed) { _, _ in
            captionDrivers = []
            adjustment = UserDefaults.standard.double(forKey: syncKey)
            automaticOffset = savedOffset
            follow(force: true)
        }
        .onChange(of: clock.tick) { _, _ in follow(); publish() }
        .onChange(of: activeDrivers) { _, drivers in publish(); clock.mixFocus = drivers; if clock.mixing { clock.refreshMix() } }
        .onChange(of: activeDrivers) { _, drivers in engine?.selectedDrivers = drivers }
        .onChange(of: selected) { _, driver in if driver != nil { captionDrivers = [] } }
        .task(id: "\(autoRead)-\(feed)") { await readCaptions() }
        .task(id: "\(feed)-\(shown != nil)-\(clock.ready)-\(autoRead)-\(resync)") { await lineUp() }
        .task(id: "\(autoRead)-\(listen)-\(microphone)-\(earRetry)") {
            guard autoRead, listen else { return }
            await ear.run(clock: clock,
                          wanted: { selected == nil && !clock.mapHidden && (phase == .active || (clock.leftForPip && !microphone)) && ProcessInfo.processInfo.thermalState != .critical },
                          microphone: microphone,
                          people: { timing?.drivers.values.map { .init(number: $0.number, name: $0.fullName, team: $0.teamName) } ?? [] })
        }
        .onDisappear { engine?.pause(); clock.mixMap = nil; RaceActivityController.shared.end() }
        .onChange(of: phase) { _, value in
            engine?.timingOnly = value == .background && !clock.mixing
            if value == .background { wasAway = true }
            if value == .active && wasAway { wasAway = false; returns += 1 }
            // Leaving stops a search for the race start. Pick it up again on return.
            if value == .inactive && liningUp { searchCutShort = true }
            if value == .active && searchCutShort {
                searchCutShort = false
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(2))
                    if automaticOffset == nil && !liningUp { lineUpFailed = false; resync += 1 }
                }
            }
            if value == .background && !clock.leftForPip { engine?.pause() }
            if value == .active && row.isLive { live.start(token: settings.usableF1TVToken) }
        }
    }

    /// The offset confirmed by a lap change last time, so this recording opens in step.
    private var savedKey: String { "pitwall.autosync." + row.id + "." + feed }
    private var savedOffset: Double? {
        adjustment == 0 && !row.isLive ? UserDefaults.standard.object(forKey: savedKey) as? Double : nil
    }

    /// Adjust from wherever the map is now, including any automatic sync.
    private func nudge(_ step: Double) { change((automaticOffset ?? baseOffset) - baseOffset + adjustment + step) }

    private func change(_ value: Double) {
        automaticOffset = nil
        if value == 0 { UserDefaults.standard.removeObject(forKey: savedKey) }
        adjustment = value
        UserDefaults.standard.set(value, forKey: syncKey)
        follow(force: true)
    }

    /// The track and the next 45 seconds of every car, for the page to draw into the small window.
    private func pictureMap() -> String? {
        let saved = UserDefaults.standard
        guard !saved.bool(forKey: "pitwall.map.tucked"), !unsynced, let engine, let state = shown, let circuit = state.circuit else { return nil }
        struct Car: Encodable { let id, name, color: String; let star: Bool; let at: [[Double]?] }
        struct Map: Encodable { let x, y, w, ratio, shade, from, step: Double; let count: Int; let path: [[Double]]; let cars: [Car] }
        let size = CGSize(width: 300, height: 246), fit = MapFit(shape: circuit, size: size)
        func place(_ point: CGPoint) -> [Double] {
            [(point.x / size.width * 1000).rounded() / 1000, (point.y / size.height * 1000).rounded() / 1000]
        }
        let from = max(0, clock.tick.time - 2), step = 0.5, count = 94
        let offset = (automaticOffset ?? baseOffset) + adjustment
        let moments = (0..<count).map { index in
            engine.positions.positions(at: row.mapTime(video: from + Double(index) * step, offset: offset, start: engine.startTime, end: engine.endTime))
        }
        let cars = state.drivers.values.map { driver in
            Car(id: driver.number, name: driver.tla, color: "#" + driver.teamColorHex.replacingOccurrences(of: "#", with: ""),
                star: settings.favoriteDriverCode != nil && driver.tla == settings.favoriteDriverCode,
                at: moments.map { $0[driver.number].map { place(fit.map($0)) } })
        }
        // Where he left it, but big enough to read in a small window.
        let w = min(0.62, max(0.36, saved.object(forKey: "pitwall.map.scale") as? Double ?? 0.29)), h = w * 0.82 * 16 / 9
        let x = (saved.object(forKey: "pitwall.map.x") as? Double ?? 0.85) - w / 2, y = (saved.object(forKey: "pitwall.map.y") as? Double ?? 0.25) - h / 2
        let map = Map(x: min(0.99 - w, max(0.01, x)), y: min(0.98 - h, max(0.02, y)), w: w, ratio: 0.82,
                      shade: saved.object(forKey: "pitwall.map.shade") as? Double ?? 0.5, from: from, step: step, count: count,
                      path: fit.mappedOutline.map(place), cars: cars)
        return (try? JSONEncoder().encode(map)).flatMap { String(data: $0, encoding: .utf8) }
    }

    /// The Lock Screen and Dynamic Island.
    private func publish() {
        guard clock.tick.running, !unsynced, let state = shown else { return }
        clock.mixMap = { pictureMap() }
        clock.prepareMix()
        if Date().timeIntervalSince(mapSent) > 12 { mapSent = Date(); clock.refreshMix() }
        var now = RaceActivity.ContentState()
        if let engine, !row.isLive, let first = engine.lapStart(1), engine.currentTime < first { now.preRace = true }
        now.lap = state.currentLap
        now.total = state.totalLaps
        switch state.flag {
        case .safetyCar: (now.flag, now.flagColor) = ("Safety car", "FFC906")
        case .vsc, .vscEnding: (now.flag, now.flagColor) = (state.flag == .vsc ? "VSC" : "VSC ending", "FFC906")
        case .red: (now.flag, now.flagColor) = ("Red flag", "FF4B4B")
        case .yellow, .doubleYellow: (now.flag, now.flagColor) = ("Yellow", "FFE94D")
        case .chequered: (now.flag, now.flagColor) = ("Finished", "FFFFFF")
        case .green, .unknown: break
        }
        func car(_ line: TimingRow, _ note: String) -> RaceActivity.Car {
            .init(position: line.position, code: state.drivers[line.number]?.tla ?? line.number,
                  color: state.drivers[line.number]?.teamColorHex ?? "888888", note: note)
        }
        now.top = state.rows.prefix(3).map { car($0, $0.position == 1 ? "Leader" : $0.gapToLeader) }
        now.focus = activeDrivers.compactMap { number in
            state.rows.first { $0.number == number }.map { car($0, selected != nil ? "Pinned" : captionDrivers.contains(number) ? "On TV" : "Mentioned") }
        }
        RaceActivityController.shared.show(title: row.weekend.replacingOccurrences(of: " Grand Prix", with: ""), session: row.session,
                                           state: now, inApp: phase == .active)
    }

    private func follow(force: Bool = false) {
        guard let engine, engine.loadingText == nil, problem == nil else { return }
        let tick = clock.tick
        let target = row.mapTime(video: tick.time, offset: (automaticOffset ?? baseOffset) + adjustment,
                                 start: engine.startTime, end: engine.endTime)
        let moving = tick.running && target > engine.startTime && target < engine.endTime
        if !moving && engine.isPlaying { engine.pause() }
        if engine.speed != clock.rate { engine.speed = clock.rate }
        if force || abs(target.timeIntervalSince(engine.currentTime)) > (moving ? 0.8 * max(1, clock.rate) : 0.1) {
            engine.seek(to: target)
        }
        if moving && !engine.isPlaying { engine.play() }
    }

    /// The timing to show, once it has loaded.
    private var shown: SessionState? {
        if row.isLive { return live.state }
        guard problem == nil, let engine, engine.loadingText == nil else { return nil }
        return engine.state
    }

    /// Beside or under the video.
    private var panel: some View {
        VStack(spacing: 0) {
            if let state = shown {
                HStack(spacing: 8) {
                    lapLabel(state)
                    Spacer(minLength: 0)
                    controls
                }.padding(.horizontal, 10).padding(.vertical, 4).background(Theme.card)
                if autoRead, listen, let note = earNote {
                    Text(note).font(.caption2).foregroundStyle(Theme.secondaryText)
                        .frame(maxWidth: .infinity).padding(.vertical, 3).background(Theme.card)
                }
                chart(state)
                ForEach(activeDrivers, id: \.self) { readout(state, $0) }
                HStack {
                    if row.isLive { liveNote } else { syncMenu }
                    Spacer(minLength: 0)
                }.padding(.horizontal, 10).padding(.vertical, 7).background(Theme.card)
            } else { waiting }
        }
    }

    /// Under the full-width video: who's in focus, then the controls.
    private var stripContent: some View {
        VStack(spacing: 0) {
            if let state = shown {
                Group {
                    if activeDrivers.isEmpty { leaders(state) }
                    else {
                        HStack(spacing: 1) { ForEach(activeDrivers, id: \.self) { readout(state, $0) } }
                    }
                }.frame(height: min(64, max(44, (place.strip?.height ?? 86) - 36)))
                HStack(spacing: 14) {
                    lapLabel(state)
                    if row.isLive { liveNote } else { syncMenu }
                    if autoRead, listen, let note = earNote {
                        Text(note).font(.caption2).foregroundStyle(Theme.secondaryText).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    controls
                }.padding(.horizontal, 12).frame(height: 36)
            }
        }
    }

    @ViewBuilder private var waiting: some View {
        VStack(spacing: 8) {
            if let problem {
                Text(problem).font(.caption).multilineTextAlignment(.center)
                Button("Retry map") { retry += 1 }.font(.caption.bold())
            } else {
                ProgressView()
                Text(engine?.loadingText ?? "Finding session map…").font(.caption2).foregroundStyle(Theme.secondaryText)
            }
        }.padding(8).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// The map would be a guess: a race recording that hasn't been matched to the timing yet.
    private var unsynced: Bool {
        !row.isLive && ["race", "sprint"].contains(row.type ?? "") && adjustment == 0 && automaticOffset == nil && baseOffset == 0
    }

    private func chart(_ state: SessionState, floating: Bool = false) -> some View {
        timingView(state, floating: floating)
            .opacity(unsynced ? 0.18 : 1).allowsHitTesting(!unsynced)
            .overlay { if unsynced { searchNote } }
    }

    private var searchNote: some View {
        VStack(spacing: 8) {
            if liningUp {
                ProgressView()
                Text("Finding the race start…").font(.caption.bold())
                Text(searchWithVideo ? "The video will jump around, then come back" : "Keep watching, the map will catch up").font(.caption2)
            } else if blind {
                // Searching would only jump his video around: every picture from this player comes back black.
                Text("This player hides its picture from Pit Wall").font(.caption.bold())
                Text("Play a racing lap. When the lap number changes, pick the new lap here.").font(.caption2)
                if let total = engine?.state.totalLaps, total > 0, total < 500 {
                    Menu("Pick the lap") { lapChoices(total) }.font(.caption.bold()).buttonStyle(.bordered)
                }
            } else if !autoRead {
                Text("Turn on Auto to line up the map").font(.caption.bold())
            } else if lineUpFailed {
                Text("Couldn’t find the race start").font(.caption.bold())
                Button("Search with the video") { searchWithVideo = true; resync += 1 }.font(.caption.bold()).buttonStyle(.bordered)
                Text("Or skip to any racing lap").font(.caption2)
            } else {
                ProgressView()
                Text("Getting ready to find the race start…").font(.caption.bold())
            }
        }.multilineTextAlignment(.center).padding(10)
    }

    @ViewBuilder private func timingView(_ state: SessionState, floating: Bool) -> some View {
        if showTower {
            TimingTowerView(state: state, selected: $selected, wide: false, favoriteCode: settings.favoriteDriverCode)
                .padding(.top, floating ? 18 : 0)
        } else {
            TrackMapView(state: state, selected: $selected, favoriteCode: settings.favoriteDriverCode,
                         broadcastDrivers: Set(selected == nil ? activeDrivers : []),
                         onDoubleTap: floating ? { withAnimation(.snappy) { mapScale = mapScale < 0.4 ? 0.45 : 0.29 } } : nil).clipped()
        }
    }

    private func readout(_ state: SessionState, _ number: String) -> some View {
        DriverReadout(state: state, number: number, source: selected != nil ? "PINNED" : captionDrivers.contains(number) ? "ON TV" : "MENTIONED") {
            selected = nil
            captionDrivers = []
            ear.clear()
        }
    }

    /// Nobody in focus, so show the front of the race. Tap to pin.
    private func leaders(_ state: SessionState) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 18) {
                ForEach(state.rows.prefix(10)) { car in
                    Button { selected = car.number } label: {
                        HStack(spacing: 5) {
                            Text("\(car.position)").foregroundStyle(Theme.secondaryText)
                            Capsule().fill(state.drivers[car.number]?.color ?? .gray).frame(width: 3, height: 22)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(state.drivers[car.number]?.tla ?? car.number).bold()
                                if !car.interval.isEmpty { Text(car.interval).font(.caption2).foregroundStyle(Theme.secondaryText) }
                            }
                        }.font(.subheadline.monospacedDigit())
                    }.buttonStyle(.plain)
                }
            }.padding(.horizontal, 12)
        }.frame(maxHeight: .infinity).background(Theme.card)
    }

    private func lapLabel(_ state: SessionState) -> some View {
        HStack(spacing: 8) {
            if !state.positionsAreExact { Text("Estimated").font(.caption2.bold()) }
            if unsynced { if floating && canFloat { Text(liningUp ? "Finding start…" : "Not synced").font(.caption.bold()).lineLimit(1).fixedSize() } }
            else if let engine, !row.isLive, let first = engine.lapStart(1), engine.currentTime < first {
                if lapVideoTime(1) != nil {
                    Button { jump(to: 1) } label: { Label("Skip to start", systemImage: "forward.end.fill").font(.caption.bold()) }
                } else { Text("Pre-race").font(.caption.bold()) }
            } else if let lap = state.currentLap {
                if !row.isLive, let total = state.totalLaps, total > 0, total < 500, lapVideoTime(1) != nil {
                    Menu {
                        Button("Race start") { jump(to: 1) }
                        ForEach(Array(stride(from: 5, through: total, by: 5)), id: \.self) { n in Button("Lap \(n)") { jump(to: n) } }
                    } label: {
                        HStack(spacing: 3) {
                            Text("Lap \(lap)").monospacedDigit()
                            Image(systemName: "chevron.down").font(.caption2)
                        }.font(.caption.bold())
                    }.accessibilityHint("Jump the video to a lap")
                } else { Text("Lap \(lap)").font(.caption.bold().monospacedDigit()) }
            }
        }
    }

    /// Where a lap begins in the video, once the two are lined up.
    private func lapVideoTime(_ lap: Int) -> Double? {
        guard let engine, let origin = row.timestamp, automaticOffset != nil || adjustment != 0,
              let at = engine.lapStart(lap) else { return nil }
        let time = at.timeIntervalSince(origin) - (automaticOffset ?? baseOffset) - adjustment
        return time > 0 && time < clock.tick.duration ? time : nil
    }

    private func jump(to lap: Int) {
        guard let time = lapVideoTime(lap) else { return }
        clock.send("seek", max(0, time - (lap == 1 ? 12 : 3)))
    }

    private var liveNote: some View {
        Text(live.state.isConnected ? "Live timing · Video may be delayed" : live.state.statusText)
            .font(.caption).foregroundStyle(Theme.secondaryText).lineLimit(1)
    }

    /// He sees the lap number change and picks it: the map jumps to the start of that lap.
    @ViewBuilder private func lapChoices(_ total: Int) -> some View {
        ForEach(1...total, id: \.self) { lap in
            Button("Lap \(lap)") {
                guard let at = engine?.lapStart(lap), let origin = row.timestamp else { return }
                change(at.timeIntervalSince(origin) - clock.tick.time - baseOffset)
                AppLog.add("sync", "He matched lap \(lap) at \(Int(clock.tick.time))s")
            }
        }
    }
    private var syncMenu: some View {
        Menu {
            ForEach([-60,-10,-1,1,10,60], id: \.self) { step in
                Button(String(format: "%+d seconds", step)) { nudge(Double(step)) }
            }
            if let engine, let total = engine.state.totalLaps, total > 0, total < 500 {
                Menu("Match start of lap") { lapChoices(total) }
            }
            Button("Find race start again") { change(0); lineUpFailed = false; resync += 1 }
        } label: {
            Label(liningUp ? "Lining up…" : adjustment != 0 ? "Synced by you" : automaticOffset != nil ? "Auto sync" : "Sync map",
                  systemImage: automaticOffset != nil && adjustment == 0 ? "checkmark.circle" : "slider.horizontal.3").font(.caption.bold())
        }
    }

    @ViewBuilder private var layoutButton: some View {
        if canFloat {
            Button { withAnimation(.snappy) { floating.toggle() } } label: {
                Image(systemName: floating ? "rectangle.split.2x1" : "pip").font(.caption.bold()).frame(width: 30, height: 30)
            }.accessibilityLabel(floating ? "Map beside the video" : "Map over the video")
        }
    }

    private var controls: some View {
        HStack(spacing: 8) {
                Button {
                    autoRead.toggle()
                    noCaptions = false
                    if !autoRead { captionDrivers = [] }
                } label: {
                    Label(autoLabel, systemImage: autoRead ? "text.viewfinder" : "viewfinder")
                        .foregroundStyle(autoRead ? Theme.green : .secondary)
                        .font(.caption.bold()).lineLimit(1).fixedSize()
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
                if !floating || !canFloat { layoutButton }
                Picker("View", selection: $showTower) {
                    Image(systemName: "map").accessibilityLabel("Track map").tag(false)
                    Image(systemName: "list.number").accessibilityLabel("Timing tower").tag(true)
                }.pickerStyle(.segmented).frame(width: 90)
        }
    }

    /// Once per recording: peek ahead at the lap counter so the map is right from the grid onwards.
    @MainActor private func lineUp() async {
        guard !row.isLive, ["race", "sprint"].contains(row.type ?? ""), adjustment == 0, savedOffset == nil, autoRead,
              clock.ready, let engine, shown != nil, let origin = row.timestamp else { return }
        if blind { searchWithVideo = false; lineUpFailed = true; return }
        // The other players can't peek, so offer to search with the video itself.
        guard clock.webEngine || searchWithVideo else { lineUpFailed = true; return }
        // One automatic try per recording each time the app is open. After that it's his choice.
        if !searchWithVideo && resync == 0 && !Self.tried.insert(savedKey).inserted { lineUpFailed = true; return }
        lineUpFailed = false
        // Let the viewer's own video get going first.
        for _ in 0..<30 where !(clock.tick.running && clock.tick.duration > 0) {
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
        }
        do { try await Task.sleep(for: .seconds(searchWithVideo ? 0.2 : 3)) } catch { return }
        guard clock.tick.duration > 0 else { lineUpFailed = true; return }
        let useVideo = searchWithVideo, home = clock.tick.time
        liningUp = true
        defer {
            liningUp = false
            searchWithVideo = false
            if useVideo { clock.send("seek", home) } else { clock.endPeek() }
        }
        AppLog.add("sync", useVideo ? "Searching with the video" : "Peeking ahead for a lap change")
        let began = Date()
        var strikes = 0
        var looks = 0, supported = true, busy = false
        let found = await LapFinder.offset(duration: clock.tick.duration, laps: engine.state.totalLaps ?? 0,
                                           lapTime: { engine.lapStart($0)?.timeIntervalSince(origin) }) { time in
            guard supported, !busy, looks < 26, Date().timeIntervalSince(began) < (useVideo ? 60 : 40) else { return nil }
            looks += 1
            if useVideo { return await lapInVideo(at: time) }
            let answer = await clock.peek(at: time)
            supported = answer.state != .unsupported
            // Two stalls in his own video and the search stops.
            if answer.state == .busy || clock.tick.buffering { strikes += 1; busy = strikes >= 2 }
            guard let image = answer.image else { return nil }
            return await CaptionReader.lap(in: image)
        }
        guard !Task.isCancelled else { return }
        let detail = "\(looks) looks, \(Int(Date().timeIntervalSince(began)))s"
        guard let found, abs(found) < 7200, adjustment == 0 else {
            AppLog.add("sync", busy ? "Stopped looking so the video could keep up (\(detail))" : supported ? "Couldn't find a lap change (\(detail))" : "This player can't peek ahead")
            lineUpFailed = true
            return
        }
        AppLog.add("sync", "Lined up: offset \(String(format: "%.1f", found))s (\(detail))")
        UserDefaults.standard.set(found, forKey: savedKey)
        automaticOffset = found
        follow(force: true)
    }

    /// Jump the viewer's own video and read the lap there.
    @MainActor private func lapInVideo(at time: Double) async -> Int? {
        clock.send("seek", time)
        for _ in 0..<32 {
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return nil }
            if abs(clock.tick.time - time) < 4, !clock.tick.buffering, clock.tick.running {
                guard let lap = await CaptionReader.read(clock)?.lap else { return nil }
                return lap
            }
        }
        return nil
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
        .onChange(of: playing?.id) { _, id in
            guard id != nil, let row = playing else { return }
            playing = nil
            PlayerHub.shared.open(row, showMap: true)
        }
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
    /// A pinned driver, or else who's on screen and who the commentators named. Two at most.
    private var activeDrivers: [String] {
        if let selected { return [selected] }
        return Focus.merge(onScreen: captionDrivers, heard: ear.drivers)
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
        captionDrivers = []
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
            let wait = ScanPace.seconds(quiet: quiet, lowPower: power.isLowPowerModeEnabled, heat: power.thermalState.rawValue,
                                         synced: row.isLive || savedOffset != nil)
            if cooling != (wait == nil) { cooling = wait == nil }
            if wait == nil { captionDrivers = [] }
            do { try await Task.sleep(for: .seconds(wait ?? 20)) } catch { return }
            guard wait != nil, phase == .active, clock.tick.running, !clock.mapHidden, !(liningUp && searchWithVideo), let state = timing else { continue }
            // A pinned driver ignores captions, and a live or hand-adjusted map ignores the lap clock.
            if selected != nil && (row.isLive || adjustment != 0) { continue }
            let video = clock.tick.time
            if !row.isLive && (video < lastVideo || video-lastVideo > 6) {
                captionDrivers = []
                align = CueAlignment()
            }
            lastVideo = video
            let began = Date()
            // Once lined up only names matter, which halves the work, so it can look more often.
            let needsLap = !row.isLive && savedOffset == nil
            let cue = await CaptionReader.read(clock, lap: needsLap)
            if blind != CaptionReader.blind {
                blind = CaptionReader.blind
                AppLog.add("captions", blind ? "Picture came back black" : "Picture readable")
            }
            PowerLog.shared.scanned(seconds: Date().timeIntervalSince(began))
            guard !Task.isCancelled, abs(clock.tick.time-video) < 5 else { continue }
            if let cue, !needsLap || !cue.caption.isEmpty || cue.remaining != nil || cue.lap != nil {
                empty = 0
                let seen = cue.drivers(in: state.drivers.mapValues(\.fullName))
                if let lap = cue.lap, lap != lastLap { AppLog.add("captions", "Broadcast lap \(lap), map lap \(state.currentLap ?? 0)") }
                quiet = (seen.isEmpty || seen == captionDrivers) && (!needsLap || cue.lap == lastLap)
                    && (cue.remaining == nil || automaticOffset != nil)
                if cue.lap != nil { lastLap = cue.lap }
                if !seen.isEmpty, selected == nil {
                    if captionDrivers != seen {
                        let who = seen.map { state.drivers[$0]?.fullName ?? $0 }.joined(separator: " + ")
                        AppLog.add("captions", "\(who) on screen (read \"\(cue.caption.prefix(60))\")")
                    }
                    captionDrivers = seen
                    lastMatch = Date()
                }
                if let engine, let origin = row.timestamp, engine.loadingText == nil, adjustment == 0 {
                    let lapTime: (Int) -> Double? = { engine.lapStart($0)?.timeIntervalSince(origin) }
                    let current = automaticOffset ?? baseOffset
                    let rough = align.jump(cue, video: video, offset: current, lapTime: lapTime)
                    let exact = align.correction(cue, video: video, practice: row.type?.hasPrefix("fp") == true, lapTime: lapTime)
                    if let exact, abs(exact) < 5400 { UserDefaults.standard.set(exact, forKey: savedKey) }
                    if let offset = exact ?? rough, abs(offset) < 5400, abs(offset - current) > 2 {
                        AppLog.add("captions", "Map moved \(Int(offset - current))s to match the broadcast (\(exact != nil ? "exact" : "right lap"))")
                        automaticOffset = offset
                        follow(force: true)
                    }
                }
            } else { empty += 1 }
            if Date().timeIntervalSince(lastMatch) > 8 { captionDrivers = [] }
            if empty >= 8 {
                noCaptions = true
                do { try await Task.sleep(for: .seconds(10)) } catch { return }
            } else { noCaptions = false }
        }
    }
}
