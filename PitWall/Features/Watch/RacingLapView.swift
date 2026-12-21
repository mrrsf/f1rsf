import SwiftUI

struct WatchView: View {
    @Environment(\.scenePhase) private var phase
    @State private var live: [RacingLap.Session]?
    @State private var archive: [RacingLap.Session]? = FreeArchive.rows
    @State private var liveError = false
    @State private var archiveError = false
    @State private var playing: RacingLap.Session?
    @State private var refresh = 0
    @State private var query = ""
    @State private var racesOnly = true

    private var results: [RacingLap.Session] {
        (archive ?? []).filter { row in
            (!racesOnly || row.type == "race") &&
            (query.isEmpty || "\(row.title) \(row.year ?? 0) \(row.weekend.contains("Chinese") ? "China Shanghai" : "")".localizedStandardContains(query))
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Live coverage")
                if let live, !live.isEmpty {
                    ForEach(live) { row in play(row) }
                } else if liveError {
                    retry("Live listings unavailable")
                } else if live == nil {
                    LoadingCard(text: "Checking live coverage…")
                } else {
                    Card {
                        Label("No live F1 session right now", systemImage: "antenna.radiowaves.left.and.right")
                            .font(.subheadline).foregroundStyle(Theme.secondaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                SectionHeader(title: "Video replays")
                Picker("Sessions", selection: $racesOnly) {
                    Text("Grands Prix").tag(true)
                    Text("All sessions").tag(false)
                }.pickerStyle(.segmented)
                if archiveError { retry("Couldn’t update replays") }
                if archive == nil && !archiveError { LoadingCard(text: "Loading replays…") }
                if archive != nil && results.isEmpty { Text("No matching replays").foregroundStyle(.secondary) }
                ForEach(results) { row in play(row) }
                Text("Free replay feeds from multiple sources. Unverified commentary is labelled. Replays follow the video clock; use Adjust to fine-tune each feed.")
                    .font(.caption).foregroundStyle(Theme.secondaryText)
                NavigationLink { WatchDirectory() } label: {
                    Label("Broadcasters, radio and highlights", systemImage: "tv")
                }
            }
            .padding().frame(maxWidth: 800).frame(maxWidth: .infinity)
        }
        .background(Theme.background)
        .navigationTitle("Watch")
        .searchable(text: $query, prompt: "Grand Prix or year")
        .toolbar {
            NavigationLink { WatchDirectory() } label: {
                Label("Broadcasters and highlights", systemImage: "tv")
            }
        }
        .task(id: "\(phase == .active)-\(refresh)") { await poll(true) }
        .task(id: "\(phase == .active)-\(refresh)") { await poll(false) }
        .fullScreenCover(item: $playing) { RacingLapPlayer(row: $0, showMap: $0.isLive) }
    }

    private func retry(_ message: String) -> some View {
        Button { refresh += 1 } label: { Label("\(message) · Retry", systemImage: "arrow.clockwise") }
    }

    private func play(_ row: RacingLap.Session) -> some View {
        Button { playing = row } label: {
            Card {
                HStack(spacing: 12) {
                    Image(systemName: "play.circle.fill").font(.largeTitle).foregroundStyle(Theme.accent)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(row.weekend).font(.headline)
                        Text(row.isLive ? "LIVE · \(row.session)" : "\(row.session) · \(row.timestamp?.formatted(date: .abbreviated, time: .omitted) ?? "")")
                            .font(.subheadline).foregroundStyle(row.isLive ? Theme.green : Theme.secondaryText)
                        if !row.isLive {
                            Text("\(row.choices().count) feed\(row.choices().count == 1 ? "" : "s")" +
                                 (row.choices().contains { $0.name.hasPrefix("Sky Sports") } ? " · Sky Sports" : ""))
                                .font(.caption2).foregroundStyle(Theme.secondaryText)
                        }
                    }
                    Spacer()
                    Image(systemName: "map").foregroundStyle(Theme.secondaryText)
                }.contentShape(Rectangle())
            }
        }.buttonStyle(.plain).accessibilityIdentifier("watch.video").accessibilityHint("Watch with an optional track map")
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
                    archive = FreeArchive.merged(rows)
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
