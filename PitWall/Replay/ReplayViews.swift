import SwiftUI

struct ReplayPickerView: View {
    @State private var year = Calendar.current.component(.year, from: Date())
    @State private var meetings: [OpenF1.Meeting] = []
    @State private var sessions: [OpenF1.Session] = []
    @State private var loading = false
    @State private var error: String?

    private var years: [Int] { Array((2023...Calendar.current.component(.year, from: Date())).reversed()) }

    var body: some View {
        List {
            Section {
                Picker("Season", selection: $year) { ForEach(years, id: \.self) { Text(String($0)).tag($0) } }
                    .pickerStyle(.menu)
            } footer: {
                Text("Replays use free OpenF1 data, which has exact car positions for every session since 2023.")
            }
            if loading { LoadingCard(text: "Loading \(String(year))…").listRowBackground(Color.clear) }
            if let error { ErrorCard(text: error) { Task { await load() } }.listRowBackground(Color.clear) }
            ForEach(meetings) { m in
                let list = sessions.filter { $0.meeting_key == m.meeting_key && ($0.end ?? .distantFuture) < Date() }
                if !list.isEmpty {
                    Section(m.meeting_name) {
                        ForEach(list) { s in
                            NavigationLink {
                                ReplayView(session: s)
                            } label: {
                                HStack {
                                    Image(systemName: s.isRace ? "flag.checkered" : "stopwatch").foregroundStyle(Theme.accent).frame(width: 24)
                                    VStack(alignment: .leading) {
                                        Text(s.session_name).font(.callout.weight(.semibold))
                                        Text(s.start?.formatted(date: .abbreviated, time: .shortened) ?? "").font(.caption).foregroundStyle(Theme.secondaryText)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Replays")
        .task(id: year) { await load() }
    }

    private func load() async {
        loading = true; error = nil
        defer { loading = false }
        do {
            async let m = OpenF1.meetings(year: year)
            async let s = OpenF1.sessions(year: year)
            meetings = try await m
                .sorted { ($0.start ?? .distantPast) > ($1.start ?? .distantPast) }
            sessions = try await s.sorted { ($0.start ?? .distantPast) > ($1.start ?? .distantPast) }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct ReplayView: View {
    let session: OpenF1.Session
    @State private var engine: ReplayEngine

    init(session: OpenF1.Session) {
        self.session = session
        _engine = State(initialValue: ReplayEngine(session: session))
    }

    var body: some View {
        ZStack {
            SessionScreen(state: engine.state, onSelect: { engine.selectedDriver = $0 }) { controls }
            if let t = engine.loadingText {
                VStack(spacing: 10) { ProgressView(); Text(t).font(.callout) }
                    .padding(24).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { SessionVideoButton(replay: session) } }
        .task { if engine.state.drivers.isEmpty { await engine.load() } }
        .onDisappear { engine.pause() }
    }

    private var controls: some View {
        VStack(spacing: 6) {
            if let e = engine.state.errorText {
                Text(e).font(.caption2).foregroundStyle(Theme.yellow).lineLimit(2)
            }
            Slider(value: Binding(get: { engine.currentTime.timeIntervalSince(engine.startTime) },
                                  set: { engine.seek(to: engine.startTime.addingTimeInterval($0)) }),
                   in: 0...max(1, engine.endTime.timeIntervalSince(engine.startTime)))
                .tint(Theme.accent)
            HStack(spacing: 18) {
                Text(elapsed).font(.caption.monospacedDigit()).foregroundStyle(Theme.secondaryText).frame(width: 60, alignment: .leading)
                Spacer()
                Button { engine.skip(-30) } label: { Image(systemName: "gobackward.30") }
                Button { engine.isPlaying ? engine.pause() : engine.play() } label: {
                    Image(systemName: engine.isPlaying ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 40))
                }
                Button { engine.skip(30) } label: { Image(systemName: "goforward.30") }
                Spacer()
                Menu {
                    ForEach([1.0, 2, 5, 10, 30, 60], id: \.self) { s in
                        Button("\(Int(s))×") { engine.speed = s }
                    }
                    if engine.state.isRace, let total = engine.state.totalLaps {
                        Menu("Jump to lap") {
                            ForEach(Array(stride(from: 1, through: total, by: 5)), id: \.self) { l in
                                Button("Lap \(l)") { engine.jump(toLap: l) }
                            }
                        }
                    }
                } label: {
                    Text("\(Int(engine.speed))×").font(.callout.weight(.bold)).frame(width: 60, alignment: .trailing)
                }
            }
            .font(.title3)
            .tint(.white)
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background(Theme.card)
        .disabled(engine.loadingText != nil)
    }

    private var elapsed: String {
        let s = Int(engine.currentTime.timeIntervalSince(engine.startTime))
        return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
    }
}
