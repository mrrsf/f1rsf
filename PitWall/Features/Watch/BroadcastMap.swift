import SwiftUI

/// Reuse the driver's selection, track renderer and timing sources from the Live and Replay screens.
struct BroadcastMap: View {
    let row: RacingLap.Session
    @Environment(LiveTimingStore.self) private var live
    @Environment(AppSettings.self) private var settings
    @Environment(\.scenePhase) private var phase
    @State private var engine: ReplayEngine?
    @State private var selected: String?
    @State private var problem: String?
    @State private var retry = 0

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
                ReplayMapControls(engine: engine)
            } else {
                ProgressView(engine?.loadingText ?? "Finding session map…")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
        .task(id: retry) { await load() }
        .onDisappear { engine?.pause() }
        .onChange(of: phase) { _, value in
            if value == .background { engine?.pause() }
            if value == .active && row.isLive { live.start(token: settings.usableF1TVToken) }
        }
    }

    private func map(_ state: SessionState) -> some View {
        TrackMapView(state: state, selected: $selected, favoriteCode: settings.favoriteDriverCode)
            .clipped()
            .overlay(alignment: .topLeading) {
                HStack {
                    Text(state.positionsAreExact ? "GPS" : "Estimated")
                    if let lap = state.currentLap { Text("Lap \(lap)") }
                }.font(.caption2.bold()).padding(6).background(.thinMaterial, in: Capsule()).padding(6)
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
            guard !Task.isCancelled else { replay.pause(); return }
            if replay.state.errorText != nil || replay.state.circuit == nil {
                problem = "Couldn’t load the track map. Video is still available."
            }
        } catch {
            if !Task.isCancelled { problem = "Couldn’t load timing data." }
        }
    }
}

private struct ReplayMapControls: View {
    let engine: ReplayEngine
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Text("Map").font(.caption.bold())
                Button { engine.skip(-10) } label: { Image(systemName: "gobackward.10") }
                Button { engine.isPlaying ? engine.pause() : engine.play() } label: {
                    Image(systemName: engine.isPlaying ? "pause.circle.fill" : "play.circle.fill").font(.title)
                }.accessibilityLabel(engine.isPlaying ? "Pause map" : "Start map")
                Button { engine.skip(10) } label: { Image(systemName: "goforward.10") }
                Spacer()
                Text(engine.currentTime.formatted(date: .omitted, time: .standard)).font(.caption.monospacedDigit())
            }
            Slider(value: Binding(get: { engine.currentTime.timeIntervalSince(engine.startTime) },
                                  set: { engine.seek(to: engine.startTime.addingTimeInterval($0)) }),
                   in: 0...max(1, engine.endTime.timeIntervalSince(engine.startTime)))
                .accessibilityLabel("Map time").tint(Theme.accent)
            Text("Align the map with the replay manually.").font(.caption2).foregroundStyle(.secondary)
        }.padding(.horizontal, 12).padding(.vertical, 5).background(Theme.card)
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
            let rows = try data.available(live: replay == nil)
            if let replay {
                playing = rows.first { $0.matchesTiming(name: replay.session_name, start: replay.start) }
                if playing == nil { message = "No English video replay is listed for this session." }
            } else {
                playing = rows.first
                if playing == nil { message = "No English F1 broadcast is live right now." }
            }
        } catch { message = "Couldn’t check coverage. Please try again." }
    }
}
