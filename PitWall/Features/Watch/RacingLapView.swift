import SwiftUI

struct RacingLapSection: View {
    let kind: VideoSession
    let start: Date?
    @Environment(\.scenePhase) private var phase
    @State private var live: [RacingLap.Session]?
    @State private var archive: [RacingLap.Session]?
    @State private var liveError = false
    @State private var archiveError = false
    @State private var playing: RacingLap.Session?
    @State private var refresh = 0
    @State private var browsing = false

    private var code: String {
        switch kind {
        case .practice1: "fp1"
        case .practice2: "fp2"
        case .practice3: "fp3"
        case .sprintQualifying: "shootout"
        case .sprint: "sprint"
        case .qualifying: "qualifying"
        case .race: "race"
        }
    }

    var body: some View {
        Section {
            if let live, !live.isEmpty {
                ForEach(live) { row in play(row) }
            } else if liveError {
                retry("Live listings unavailable")
            } else if live == nil {
                ProgressView("Checking live coverage…")
            } else {
                Label("No live English F1 session right now", systemImage: "antenna.radiowaves.left.and.right")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            if let archive {
                if let match = archive.first(where: { $0.matches(code, start) }) {
                    play(match)
                }
                Button { browsing = true } label: {
                    HStack {
                        Label("Browse replays", systemImage: "play.rectangle.on.rectangle")
                        Spacer()
                        Text("\(archive.filter { $0.type == "race" }.count) races").foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").font(.caption)
                    }
                }
                .disabled(archive.isEmpty)
            } else if !archiveError {
                ProgressView("Loading replays…")
            }
            if archiveError { retry("Couldn’t update replays") }
        } header: {
            Text("RacingLap · English")
        } footer: {
            Text("Live sessions appear automatically. Replays use RacingLap’s embedded player and may contain ads.")
        }
        .task(id: "\(phase == .active)-\(refresh)") { await poll(true) }
        .task(id: "\(phase == .active)-\(refresh)") { await poll(false) }
        .fullScreenCover(item: $playing) { RacingLapPlayer(row: $0) }
        .sheet(isPresented: $browsing) {
            RacingLapArchive(rows: archive ?? [])
        }
    }

    private func retry(_ message: String) -> some View {
        Button { refresh += 1 } label: { Label("\(message) · Retry", systemImage: "arrow.clockwise") }
    }

    private func play(_ row: RacingLap.Session) -> some View {
        Button { playing = row } label: {
            Label {
                VStack(alignment: .leading) {
                    Text(row.title).font(.headline)
                    Text(row.isLive ? "LIVE NOW" : "Play replay").font(.caption.bold())
                        .foregroundStyle(row.isLive ? Theme.green : Theme.accent)
                }
            } icon: { Image(systemName: "play.circle.fill").font(.title) }
        }.buttonStyle(.plain)
    }

    @MainActor private func poll(_ current: Bool) async {
        guard phase == .active else { return }
        while !Task.isCancelled {
            var delay = 60
            do {
                let data = try await RacingLap.fetch(live: current)
                let rows = try data.available(live: current)
                try Task.checkCancellation()
                if current {
                    live = rows
                    liveError = false
                    delay = max(data.refresh, data.events?.isEmpty == true ? 60 : 10)
                } else {
                    archive = rows
                    archiveError = false
                    delay = max(300, data.refresh)
                }
            } catch {
                guard !Task.isCancelled else { return }
                if current { live = nil; liveError = true } else { archiveError = true }
            }
            try? await Task.sleep(for: .seconds(min(delay, 3600)))
        }
    }
}

private struct RacingLapArchive: View {
    let rows: [RacingLap.Session]
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var racesOnly = true
    @State private var playing: RacingLap.Session?
    private var results: [RacingLap.Session] {
        rows.filter { row in
            (!racesOnly || row.type == "race") &&
            (query.isEmpty || "\(row.title) \(row.year ?? 0)".localizedStandardContains(query))
        }
    }
    var body: some View {
        NavigationStack {
            List {
                Picker("Sessions", selection: $racesOnly) {
                    Text("Grands Prix").tag(true)
                    Text("All sessions").tag(false)
                }.pickerStyle(.segmented)
                if results.isEmpty { Text("No matching replays").foregroundStyle(.secondary) }
                ForEach(results) { row in
                    Button { playing = row } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(row.weekend).font(.headline)
                                Text("\(row.session) · \(row.timestamp?.formatted(date: .abbreviated, time: .omitted) ?? "")")
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "play.circle.fill").font(.title2).foregroundStyle(Theme.accent)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
            .navigationTitle("Race replays")
            .searchable(text: $query, prompt: "Grand Prix or year")
            .toolbar { Button("Done") { dismiss() } }
            .fullScreenCover(item: $playing) { RacingLapPlayer(row: $0) }
        }
    }
}
