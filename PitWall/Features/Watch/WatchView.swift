import SwiftUI

struct Broadcaster: Hashable, Identifiable {
    var name: String
    var detail: String
    var url: String
    var free: Bool = false
    var id: String { name }
}

enum Broadcasters {
    static let countries: [(code: String, name: String)] = [
        ("GB", "United Kingdom"), ("IE", "Ireland"), ("US", "United States"), ("CA", "Canada"),
        ("AU", "Australia"), ("NZ", "New Zealand"), ("DE", "Germany"), ("AT", "Austria"),
        ("CH", "Switzerland"), ("NL", "Netherlands"), ("BE", "Belgium"), ("LU", "Luxembourg"),
        ("FR", "France"), ("IT", "Italy"), ("ES", "Spain"), ("PT", "Portugal"),
        ("IL", "Israel"), ("AE", "United Arab Emirates"), ("IN", "India"), ("JP", "Japan"),
        ("BR", "Brazil"), ("MX", "Mexico"), ("HU", "Hungary"), ("ZA", "South Africa"),
        ("OTHER", "Somewhere else")
    ]

    static let f1tv = Broadcaster(name: "F1 TV", detail: "Official live coverage and full session replays where sold",
                                  url: "https://f1tv.formula1.com")

    static func forCountry(_ code: String) -> [Broadcaster] {
        switch code {
        case "GB": [
            .init(name: "Sky Sports F1", detail: "Every session live; subscription required", url: "https://www.skysports.com/f1"),
            .init(name: "NOW Sports", detail: "Sky Sports streaming membership", url: "https://www.nowtv.com/watch/sports"), f1tv
        ]
        case "IE": [
            .init(name: "Sky Sports F1", detail: "Every session live; subscription required", url: "https://www.skysports.com/f1"),
            .init(name: "NOW Sports", detail: "Sky Sports streaming membership", url: "https://www.nowtv.com/watch/sports"), f1tv
        ]
        case "US": [
            .init(name: "Apple TV", detail: "Every session live; paid subscription (2027 free-event schedule not confirmed)", url: "https://tv.apple.com"), f1tv
        ]
        case "CA": [
            .init(name: "TSN / RDS", detail: "Canada's 2026 official live broadcaster", url: "https://www.tsn.ca/formula-1"), f1tv
        ]
        case "AU": [
            .init(name: "Kayo / Foxtel", detail: "Live coverage; subscription required", url: "https://kayosports.com.au"), f1tv
        ]
        case "NZ": [
            .init(name: "Sky Sport NZ", detail: "Live coverage; subscription required", url: "https://www.sky.co.nz/sport"), f1tv
        ]
        case "DE": [
            .init(name: "Sky Deutschland", detail: "Live coverage; subscription required", url: "https://sport.sky.de/formel-1"), f1tv
        ]
        case "AT": [f1tv]
        case "BE": [
            .init(name: "Play Sports", detail: "Dutch-language live coverage; subscription required", url: "https://www.playsports.be"), f1tv
        ]
        case "LU": [f1tv]
        case "FR": [
            .init(name: "Canal+", detail: "Live coverage; subscription required", url: "https://www.canalplus.com/sport/formule-1"), f1tv
        ]
        case "IT": [
            .init(name: "Sky Sport F1", detail: "Every session live; subscription required", url: "https://sport.sky.it/formula-1"), f1tv
        ]
        case "ES": [
            .init(name: "DAZN", detail: "Live coverage; subscription required", url: "https://www.dazn.com"), f1tv
        ]
        case "PT": [
            .init(name: "Sport TV", detail: "Live coverage; subscription required", url: "https://www.sporttv.pt"), f1tv
        ]
        case "JP": [
            .init(name: "DAZN / Fuji TV", detail: "Live coverage; subscription required", url: "https://www.dazn.com"), f1tv
        ]
        case "IN": [
            .init(name: "FanCode", detail: "Live coverage; event pass or subscription required", url: "https://www.fancode.com"), f1tv
        ]
        case "MX": [
            .init(name: "Sky Sports Mexico", detail: "Full live coverage; subscription required", url: "https://www.skyplus.com.mx"), f1tv
        ]
        case "BR": [
            .init(name: "TV Globo / sportv", detail: "Some races on free-to-air TV Globo; online F1 availability varies by event", url: "https://globoplay.globo.com"), f1tv
        ]
        default: [f1tv]
        }
    }
}

struct WatchView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(SeasonStore.self) private var season
    @Environment(\.openURL) private var openURL
    @State private var selectedRaceID: String?
    @State private var selectedSessionKind: Jolpica.WeekendSession.Kind = .race
    @State private var selectedProvider: VideoProvider?

    private var races: [Jolpica.Race] {
        season.races.sorted { ($0.raceDate ?? .distantPast) > ($1.raceDate ?? .distantPast) }
    }

    private var selectedRace: Jolpica.Race? {
        races.first { $0.id == selectedRaceID } ?? season.nextRace ?? races.first
    }

    private var sessions: [Jolpica.WeekendSession] {
        selectedRace?.sessions ?? []
    }

    private var selectedSession: Jolpica.WeekendSession? {
        sessions.first { $0.kind == selectedSessionKind }
            ?? sessions.first { $0.kind == .race }
            ?? sessions.last
    }

    private var selectedCountryName: String {
        Broadcasters.countries.first { $0.code == settings.countryCode }?.name ?? "your country"
    }

    private var selectedEvent: VideoEvent? {
        selectedRace.map(VideoProviderRegistry.videoEvent(from:))
    }

    private var selectedVideoSession: VideoSession {
        selectedSession.map { VideoProviderRegistry.videoSession(from: $0.kind) } ?? .race
    }

    private var liveProviders: [VideoProvider] {
        guard let selectedEvent else { return [] }
        return VideoProviderRegistry.providers(for: .live, event: selectedEvent, session: selectedVideoSession,
                                               sessionStart: selectedSession?.start, country: settings.countryCode)
    }

    private var replayProviders: [VideoProvider] {
        guard let selectedEvent else { return [] }
        return VideoProviderRegistry.providers(for: .replay, event: selectedEvent, session: selectedVideoSession,
                                               sessionStart: selectedSession?.start, country: settings.countryCode)
    }

    private var highlightProviders: [VideoProvider] {
        let event = selectedEvent ?? VideoEvent(season: 0, circuitID: "", raceName: "Formula 1", raceDate: Date())
        return VideoProviderRegistry.providers(for: .highlights, event: event, session: selectedVideoSession,
                                               sessionStart: selectedSession?.start, country: settings.countryCode)
    }

    var body: some View {
        List {
            Section {
                if races.isEmpty {
                    HStack(spacing: 10) {
                        if season.isLoading { ProgressView() }
                        Text(season.isLoading ? "Loading the race calendar…" : "Race calendar unavailable")
                            .foregroundStyle(Theme.secondaryText)
                    }
                } else {
                    Picker("Grand Prix", selection: Binding(
                        get: { selectedRace?.id ?? "" },
                        set: { selectedRaceID = $0 }
                    )) {
                        ForEach(races) { race in
                            Text("\(race.season) · \(race.shortName)").tag(race.id)
                        }
                    }

                    if sessions.count > 1 {
                        Picker("Session", selection: Binding(
                            get: { selectedSession?.kind ?? .race },
                            set: { selectedSessionKind = $0 }
                        )) {
                            ForEach(sessions) { session in
                                Text(session.kind.rawValue).tag(session.kind)
                            }
                        }
                    }

                    if let selectedRace, let selectedSession {
                        Label("\(selectedRace.shortName) · \(selectedSession.kind.rawValue) · \(selectedSession.start.formatted(date: .abbreviated, time: .shortened))",
                              systemImage: selectedSession.isLive ? "dot.radiowaves.left.and.right" : "calendar")
                            .font(.caption)
                            .foregroundStyle(selectedSession.isLive ? Theme.green : Theme.secondaryText)
                    }
                }
            } header: {
                Text("Choose a race and session")
            } footer: {
                Text("Select a session for a matching replay, or browse the full RacingLap archive below.")
            }

            RacingLapSection(kind: selectedVideoSession, start: selectedSession?.start)

            Section {
                if let selectedSession, selectedSession.end <= Date() {
                    unavailableMessage("This session has finished. No provider is shown as live for it now.")
                } else if liveProviders.isEmpty {
                    unavailableMessage("No additional free English live coverage in \(selectedCountryName).")
                } else {
                    if let selectedSession, !selectedSession.isLive {
                        Text("Scheduled for the selected event. The provider controls the exact start and local availability.")
                            .font(.caption).foregroundStyle(Theme.secondaryText)
                    } else {
                        Label("The selected session is in its scheduled live window", systemImage: "dot.radiowaves.left.and.right")
                            .font(.caption.bold()).foregroundStyle(Theme.green)
                    }
                    ForEach(liveProviders) { provider in providerRow(provider) }
                }
            } header: {
                Text("Regional live coverage")
            } footer: {
                Text("Only providers with English commentary confirmed or expected from their official feed are listed. A live option also requires published event/session rights; provider territory checks still apply.")
            }

            Section {
                if let selectedSession, selectedSession.end > Date() {
                    unavailableMessage("Full replays appear after the session finishes. Select a past race to see confirmed free replay services.")
                } else if replayProviders.isEmpty {
                    unavailableMessage("No additional free English replays in \(selectedCountryName).")
                } else {
                    ForEach(replayProviders) { provider in providerRow(provider) }
                }
            } header: {
                Text("Regional replay services")
            } footer: {
                Text("Replay catalogues and linear channels have different availability. Each provider card states when the selected event may appear and whether its own guide must be used.")
            }

            Section {
                if let f1 = highlightProviders.first(where: { $0.id == "f1-youtube-highlights" }) {
                    OfficialF1VideoEmbed()
                        .frame(height: 220)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .listRowInsets(EdgeInsets())
                        .accessibilityLabel("Official Formula 1 YouTube videos and highlights")
                    Text("\(f1.availabilityLabel). Free through YouTube's embedded player.")
                        .font(.caption).foregroundStyle(Theme.secondaryText)
                }
                if let sky = highlightProviders.first(where: { $0.id == "sky-youtube-highlights" }) {
                    providerRow(sky)
                }
            } header: {
                Text("Free highlights")
            } footer: {
                Text("The official F1 playlist includes highlights and onboard videos, not full live race broadcasts. YouTube keeps control of playback quality and full-screen controls.")
            }

            Section {
                ForEach(Broadcasters.forCountry(settings.countryCode)) { broadcaster in
                    Button {
                        if let url = URL(string: broadcaster.url) { openURL(url) }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: broadcaster.free ? "play.tv" : "tv")
                                .font(.title3).frame(width: 36, height: 36)
                                .background(Theme.accent.opacity(0.18), in: RoundedRectangle(cornerRadius: 10))
                                .foregroundStyle(Theme.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(broadcaster.name).font(.headline)
                                Text(broadcaster.detail).font(.caption).foregroundStyle(Theme.secondaryText)
                            }
                            Spacer()
                            Image(systemName: "arrow.up.right").foregroundStyle(Theme.secondaryText)
                        }
                    }
                    .tint(.primary)
                }
            } header: {
                Text("Other official broadcasters · \(selectedCountryName)")
            } footer: {
                Text("F1 TV stays in its official service because its current terms prohibit framing it inside another app. Broadcaster terms, subscriptions and country rights apply.")
            }

            Section {
                Button("BBC Radio 5 Live") { openURL(BBCCommentary.fiveLive) }
                Button("BBC 5 Sports Extra") { openURL(BBCCommentary.sportsExtra) }
                Button("BBC 5 Sports Extra 2") { openURL(BBCCommentary.sportsExtra2) }
            } header: {
                Text("Free English commentary")
            } footer: {
                Text("BBC radio coverage is available in the UK. It can be played alongside a picture broadcast where your video provider permits.")
            }

            Section {
                Picker("My country", selection: Binding(get: { settings.countryCode }, set: { settings.countryCode = $0 })) {
                    ForEach(Broadcasters.countries, id: \.code) { Text($0.name).tag($0.code) }
                }
                Button("F1's \"Where to watch\" page") {
                    openURL(URL(string: "https://www.formula1.com/en/information/f1-broadcast-information.45y3LNsT1D6VoK0ZmX8ciJ")!)
                }
            }
        }
        .navigationTitle("Watch")
        .task {
            await season.load()
            if selectedRaceID == nil { selectedRaceID = season.nextRace?.id ?? season.races.last?.id }
        }
        .onChange(of: selectedRaceID) { _, _ in selectedSessionKind = .race }
        .sheet(item: $selectedProvider) { provider in
            VideoPlayerSheet(provider: provider)
        }
    }

    private func providerRow(_ provider: VideoProvider) -> some View {
        Button { selectedProvider = provider } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline) {
                    Text(provider.name).font(.headline)
                    Spacer()
                    Text(provider.freeLabel.uppercased())
                        .font(.caption2.bold())
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Theme.green.opacity(0.2), in: Capsule())
                        .foregroundStyle(Theme.green)
                }
                Text(provider.availabilityLabel).font(.subheadline)
                Text(provider.commentaryLanguage.rawValue)
                    .font(.caption).foregroundStyle(Theme.secondaryText)
                Text("\(provider.registrationLabel) · \(provider.territoryLabel)")
                    .font(.caption).foregroundStyle(Theme.secondaryText)
                if provider.content == .replay, let race = selectedRace {
                    Text(provider.id == "plex-f1-replay"
                         ? "Scheduled channel: check its guide for this Grand Prix; exact airtime varies."
                         : "After opening, choose \(race.shortName) · \(selectedSession?.kind.rawValue ?? "Grand Prix") in the provider's F1 catalogue.")
                        .font(.caption2).foregroundStyle(Theme.secondaryText)
                }
                HStack(spacing: 5) {
                    Image(systemName: "play.rectangle.fill")
                    Text(provider.route.isYouTubeRoute ? "Play in Pit Wall" : "Open provider player in Pit Wall")
                }
                .font(.caption.bold()).foregroundStyle(Theme.accent).padding(.top, 2)
            }
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Loads the provider's player inside the app")
    }

    private func unavailableMessage(_ text: String) -> some View {
        Label(text, systemImage: "info.circle")
            .font(.subheadline)
            .foregroundStyle(Theme.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private extension VideoPlaybackRoute {
    var isYouTubeRoute: Bool {
        if case .youtubePlaylist = self { return true }
        return false
    }
}
