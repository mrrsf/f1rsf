import SwiftUI

/// The track map (or timing tower) shown beside an official video.
/// During a live session it uses live timing; otherwise it replays a session you pick, at your own pace.
struct OfficialMapPane: View {
    @Environment(LiveTimingStore.self) private var live
    @Environment(SeasonStore.self) private var season
    @Environment(AppSettings.self) private var settings
    @State private var engine: ReplayEngine?
    @State private var sessions: [OpenF1.Session] = []
    @State private var chosen: OpenF1.Session?
    @State private var selected: String?
    @State private var showTower = false
    @State private var problem: String?

    private var isLive: Bool { live.isRunning }
    private var currentState: SessionState? {
        if isLive { return live.state }
        guard let engine, engine.loadingText == nil else { return nil }
        return engine.state
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Group {
                if let state = currentState {
                    if showTower {
                        TimingTowerView(state: state, selected: $selected, wide: false, favoriteCode: settings.favoriteDriverCode)
                    } else {
                        TrackMapView(state: state, selected: $selected, favoriteCode: settings.favoriteDriverCode).clipped()
                    }
                } else if let problem {
                    VStack(spacing: 10) {
                        Text(problem).font(.callout).foregroundStyle(Theme.secondaryText).multilineTextAlignment(.center)
                        Button("Try again") { Task { await load(chosen) } }
                    }.padding()
                } else {
                    ProgressView(engine?.loadingText ?? "Loading the map…").tint(.white)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if let state = currentState, let number = selected {
                DriverReadout(state: state, number: number, source: "PINNED") { selected = nil }
            }
            if !isLive, let engine, engine.loadingText == nil { replayBar(engine) }
        }
        .background(Theme.background)
        .task {
            if season.liveSession != nil { live.start(token: settings.usableF1TVToken); return }
            await loadSessions()
        }
        .onChange(of: selected) { _, value in engine?.selectedDriver = isLive ? nil : value }
        .onChange(of: isLive) { _, _ in selected = nil }
        .onDisappear { engine?.pause() }
    }

    private var header: some View {
        HStack(spacing: 8) {
            if isLive {
                Circle().fill(Theme.accent).frame(width: 7, height: 7)
                Text("LIVE · \(live.state.title)").font(.caption.bold()).lineLimit(1)
            } else {
                Menu {
                    ForEach(sessions.reversed()) { s in
                        Button("\(s.country_name ?? "") · \(s.session_name)") { Task { await load(s) } }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(chosen.map { "\($0.country_name ?? "") · \($0.session_name)" } ?? "Choose a session")
                            .font(.caption.bold()).lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down").font(.caption2)
                    }
                }
            }
            Spacer()
            if let lap = currentState?.currentLap {
                Text("Lap \(lap)").font(.caption.monospacedDigit().bold()).foregroundStyle(Theme.secondaryText)
            }
            Picker("", selection: $showTower) {
                Image(systemName: "map").tag(false)
                Image(systemName: "list.number").tag(true)
            }
            .pickerStyle(.segmented).frame(width: 90)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Theme.card)
    }

    private func replayBar(_ e: ReplayEngine) -> some View {
        HStack(spacing: 18) {
            Button { e.skip(-30) } label: { Image(systemName: "gobackward.30") }
            Button { e.isPlaying ? e.pause() : e.play() } label: {
                Image(systemName: e.isPlaying ? "pause.fill" : "play.fill").font(.title3)
            }
            Button { e.skip(30) } label: { Image(systemName: "goforward.30") }
            Slider(value: Binding(get: { e.currentTime.timeIntervalSince(e.startTime) },
                                  set: { e.seek(to: e.startTime.addingTimeInterval($0)) }),
                   in: 0...max(1, e.endTime.timeIntervalSince(e.startTime)))
            Menu {
                ForEach([1.0, 2, 5, 10, 30], id: \.self) { s in Button("\(Int(s))×") { e.speed = s } }
                if let total = e.state.totalLaps, total > 0 {
                    Menu("Jump to lap") {
                        ForEach(Array(stride(from: 1, through: total, by: 5)), id: \.self) { l in
                            Button("Lap \(l)") { e.jump(toLap: l) }
                        }
                    }
                }
            } label: { Text("\(Int(e.speed))×").font(.caption.bold()).frame(width: 34) }
        }
        .tint(.white)
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Theme.card)
    }

    private func loadSessions() async {
        let year = Calendar.current.component(.year, from: Date())
        var list = (try? await OpenF1.sessions(year: year)) ?? []
        if !list.contains(where: { ($0.end ?? .distantFuture) < Date() }) {
            list = (try? await OpenF1.sessions(year: year - 1)) ?? []
        }
        sessions = list.filter { ($0.end ?? .distantFuture) < Date() }.sorted { ($0.start ?? .distantPast) < ($1.start ?? .distantPast) }
        // Default to the most recent race.
        await load(sessions.last(where: { $0.isRace }) ?? sessions.last)
    }

    private func load(_ s: OpenF1.Session?) async {
        guard let s else { problem = "No sessions to show yet."; return }
        engine?.pause()
        problem = nil
        selected = nil
        chosen = s
        let e = ReplayEngine(session: s)
        engine = e
        await e.load()
        if e.state.circuit == nil { problem = "Couldn't load this track map." }
    }
}
