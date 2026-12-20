import SwiftUI

struct LiveTab: View {
    @Environment(LiveTimingStore.self) private var live
    @Environment(SeasonStore.self) private var season
    @Environment(AppSettings.self) private var settings

    var body: some View {
        NavigationStack {
            Group {
                if live.isRunning {
                    SessionScreen(state: live.state) { statusStrip }
                        .toolbar(.hidden, for: .navigationBar)
                } else {
                    idle
                }
            }
            .background(Theme.background)
        }
        .onAppear { autoStart() }
        .onChange(of: season.races.count) { _, _ in autoStart() }
    }

    private func autoStart() {
        if season.liveSession != nil, !live.isRunning { live.start(token: settings.usableF1TVToken) }
    }

    /// True when the feed is showing a session that has already ended (nothing will move).
    private var sessionFinished: Bool {
        let st = live.state.sessionStatus.lowercased()
        return live.state.isConnected && ["ends", "finished", "finalised", "inactive"].contains(st)
    }

    private var finishedBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "flag.checkered").font(.title3).foregroundStyle(Theme.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text("Session finished").font(.subheadline.bold())
                Text("Cars only move during a live session. Watch the replay to see this one.")
                    .font(.caption).foregroundStyle(Theme.secondaryText)
            }
            Spacer(minLength: 4)
            NavigationLink { ReplayPickerView() } label: {
                Text("Watch replay").font(.caption.bold())
            }
            .buttonStyle(.borderedProminent).tint(Theme.accent)
        }
        .padding(12)
        .background(Theme.card)
    }

    private var statusStrip: some View {
        VStack(spacing: 0) {
        if sessionFinished { finishedBanner }
        HStack(spacing: 8) {
            Circle().fill(live.state.isConnected ? Theme.green : Theme.yellow).frame(width: 7, height: 7)
            Text(live.state.isConnected ? (sessionFinished ? "Session finished" : live.state.sessionStatus.isEmpty ? "Live timing connected" : "Session: \(live.state.sessionStatus)") : live.state.statusText)
                .font(.caption2).foregroundStyle(Theme.secondaryText).lineLimit(1)
            Spacer()
            if !live.state.positionsAreExact && settings.f1tvToken == nil {
                NavigationLink { F1TVLoginView() } label: { Text("Exact positions").font(.caption2.bold()) }
            }
            BBCCommentaryMenu { Label("Commentary", systemImage: "radio").font(.caption2.bold()) }
            Button("Stop") { live.stop() }.font(.caption2.bold())
        }
        .padding(.horizontal, 14).padding(.vertical, 6)
        .background(Theme.card)
        }
    }

    private var idle: some View {
        ScrollView {
            VStack(spacing: 14) {
                Card {
                    VStack(alignment: .leading, spacing: 12) {
                        Label("No session live right now", systemImage: "dot.radiowaves.left.and.right")
                            .font(.headline)
                        if let next = season.nextSession {
                            Text("Next: \(next.race.shortName) \(next.kind.rawValue)")
                                .font(.subheadline).foregroundStyle(Theme.secondaryText)
                            Countdown(target: next.start)
                            Text(next.start.formatted(.dateTime.weekday(.wide).day().month().hour().minute()))
                                .font(.caption).foregroundStyle(Theme.secondaryText)
                        }
                        Text("The live map and timing open here automatically when a session starts.")
                            .font(.caption).foregroundStyle(Theme.secondaryText)
                        Button {
                            live.start(token: settings.usableF1TVToken)
                        } label: {
                            Label("Connect to live timing now", systemImage: "bolt.fill").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent).tint(Theme.accent)
                        Text("With no session on, this shows the last session's final order, and nothing moves.")
                            .font(.caption2).foregroundStyle(Theme.secondaryText)
                    }
                }
                NavigationLink { ReplayPickerView() } label: {
                    Card {
                        HStack(spacing: 12) {
                            Image(systemName: "play.rectangle.on.rectangle.fill").font(.title2).foregroundStyle(Theme.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Watch a replay").font(.headline)
                                Text("Any session since 2023, with real car positions on the map").font(.caption).foregroundStyle(Theme.secondaryText)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(Theme.secondaryText)
                        }
                    }
                }
                .buttonStyle(.plain)
                BBCCommentaryMenu {
                    Card {
                        HStack(spacing: 12) {
                            Image(systemName: "radio.fill").font(.title2).foregroundStyle(Theme.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("English commentary").font(.headline)
                                Text("BBC Radio 5 Live, free, every session").font(.caption).foregroundStyle(Theme.secondaryText)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(Theme.secondaryText)
                        }
                    }
                }
                .buttonStyle(.plain)
                NavigationLink { WatchView() } label: {
                    Card {
                        HStack(spacing: 12) {
                            Image(systemName: "tv.fill").font(.title2).foregroundStyle(Theme.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Where to watch").font(.headline)
                                Text("Official broadcasters for your country").font(.caption).foregroundStyle(Theme.secondaryText)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(Theme.secondaryText)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
            .padding()
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Live")
    }
}
