import SwiftUI
import MapKit

struct ScheduleView: View {
    @Environment(SeasonStore.self) private var season
    @State private var showPast = false

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 10) {
                    if season.isLoading && season.races.isEmpty { LoadingCard(text: "Loading calendar…") }
                    if let e = season.error, season.races.isEmpty { ErrorCard(text: e) { Task { await season.load(force: true) } } }
                    if !season.pastRaces.isEmpty {
                        Button { withAnimation { showPast.toggle() } } label: {
                            Label(showPast ? "Hide completed races" : "Show \(season.pastRaces.count) completed races",
                                  systemImage: showPast ? "chevron.up" : "chevron.down")
                                .font(.callout.weight(.semibold)).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                    ForEach(showPast ? season.races : season.upcomingRaces) { race in
                        NavigationLink(value: race) { RaceRow(race: race, isNext: race.id == season.nextRace?.id) }
                            .buttonStyle(.plain)
                    }
                    if !season.races.isEmpty && season.upcomingRaces.isEmpty && !showPast {
                        Card { Text("The season is over. Next year's calendar appears here as soon as it's published.").foregroundStyle(Theme.secondaryText) }
                    }
                }
                .padding()
                .frame(maxWidth: 760).frame(maxWidth: .infinity)
            }
            .background(Theme.background)
            .navigationTitle("Calendar \(season.season)")
            .navigationDestination(for: Jolpica.Race.self) { RaceWeekendView(race: $0) }
            .refreshable { await season.load(force: true) }
        }
    }
}

struct RaceRow: View {
    var race: Jolpica.Race
    var isNext: Bool
    var body: some View {
        let done = (race.raceDate ?? .distantFuture) < Date()
        Card {
            HStack(spacing: 14) {
                VStack(spacing: 0) {
                    Text("R\(race.round)").font(.caption.weight(.heavy)).foregroundStyle(isNext ? Theme.accent : Theme.secondaryText)
                    Text(Flags.emoji(forCountry: race.country)).font(.title)
                }
                .frame(width: 44)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(race.shortName).font(.headline)
                        if race.isSprintWeekend { Text("SPRINT").font(.system(size: 9, weight: .heavy)).padding(.horizontal, 5).padding(.vertical, 2).background(Theme.accent.opacity(0.3), in: Capsule()) }
                    }
                    Text(race.Circuit.circuitName).font(.caption).foregroundStyle(Theme.secondaryText).lineLimit(1)
                    Text(dateRange).font(.caption.weight(.semibold)).foregroundStyle(done ? Theme.secondaryText : .white)
                }
                Spacer()
                if isNext, let s = race.sessions.first(where: { $0.end > Date() }) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(s.kind.short).font(.caption2.bold()).foregroundStyle(Theme.secondaryText)
                        Countdown(target: s.start, compact: true).font(.callout.weight(.bold))
                    }
                } else if done {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.secondaryText)
                }
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(isNext ? Theme.accent : .clear, lineWidth: 1.5))
    }
    private var dateRange: String {
        let f = DateFormatter(); f.setLocalizedDateFormatFromTemplate("d MMM")
        return "\(f.string(from: race.weekendStart)) – \(f.string(from: race.raceDate ?? race.weekendStart))"
    }
}

struct RaceWeekendView: View {
    let race: Jolpica.Race
    @Environment(SeasonStore.self) private var season
    @Environment(AppSettings.self) private var settings
    @State private var results: Jolpica.Race?
    @State private var quali: Jolpica.Race?
    @State private var sprint: Jolpica.Race?
    @State private var forecast: [ForecastDay] = []
    @State private var replaySession: OpenF1.Session?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                SectionHeader(title: "Sessions", trailing: "Your time")
                Card(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(race.sessions) { s in
                            HStack {
                                Text(s.kind.rawValue).font(.callout.weight(s.kind.isMajor ? .bold : .regular))
                                if s.isLive { Text("LIVE").font(.caption2.bold()).padding(.horizontal, 5).background(Theme.accent, in: Capsule()) }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 1) {
                                    Text(s.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                                        .font(.caption).foregroundStyle(Theme.secondaryText)
                                    Text(s.start.formatted(date: .omitted, time: .shortened)).font(.callout.monospacedDigit().weight(.semibold))
                                }
                            }
                            .padding(.horizontal, 14).padding(.vertical, 10)
                            .opacity(s.end < Date() ? 0.5 : 1)
                            Divider().overlay(Theme.hairline)
                        }
                    }
                }
                if !forecast.isEmpty {
                    SectionHeader(title: "Weather forecast")
                    Card {
                        HStack {
                            ForEach(forecast) { d in
                                VStack(spacing: 4) {
                                    Text(d.date.formatted(.dateTime.weekday(.abbreviated))).font(.caption.bold())
                                    Image(systemName: d.symbol).symbolRenderingMode(.multicolor).font(.title2)
                                    Text("\(settings.temperature(d.max)) / \(settings.temperature(d.min))").font(.caption2)
                                    Text("\(d.rainChance)% rain").font(.caption2).foregroundStyle(Theme.secondaryText)
                                }
                                .frame(maxWidth: .infinity)
                            }
                        }
                    }
                }
                if let replaySession {
                    NavigationLink { ReplayView(session: replaySession) } label: {
                        Label("Replay this race with the live map", systemImage: "play.rectangle.fill")
                            .font(.headline).frame(maxWidth: .infinity).padding(12)
                            .background(Theme.accent, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                }
                if let r = results?.Results, !r.isEmpty {
                    SectionHeader(title: "Race result")
                    ResultTable(results: r).spoilerGuard(settings.spoilerFree)
                }
                if let r = sprint?.SprintResults, !r.isEmpty {
                    SectionHeader(title: "Sprint result")
                    ResultTable(results: r).spoilerGuard(settings.spoilerFree)
                }
                if let q = quali?.QualifyingResults, !q.isEmpty {
                    SectionHeader(title: "Qualifying")
                    QualifyingTable(results: q).spoilerGuard(settings.spoilerFree)
                }
                if let lat = Double(race.Circuit.Location?.lat ?? ""), let lon = Double(race.Circuit.Location?.long ?? "") {
                    SectionHeader(title: "Circuit")
                    Map(initialPosition: .region(MKCoordinateRegion(center: .init(latitude: lat, longitude: lon),
                                                                     span: .init(latitudeDelta: 0.03, longitudeDelta: 0.03)))) {
                        Marker(race.Circuit.circuitName, systemImage: "flag.checkered", coordinate: .init(latitude: lat, longitude: lon))
                    }
                    .mapStyle(.hybrid)
                    .frame(height: 220)
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                }
                if let u = race.url.flatMap(URL.init(string:)) {
                    Link(destination: u) { Label("History on Wikipedia", systemImage: "book") }.font(.callout)
                }
            }
            .padding()
            .frame(maxWidth: 760).frame(maxWidth: .infinity)
        }
        .background(Theme.background)
        .navigationTitle(race.shortName)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(Flags.emoji(forCountry: race.country))  Round \(race.round) · \(race.season)").font(.caption.bold()).foregroundStyle(Theme.secondaryText)
            Text(race.raceName).font(.title.weight(.heavy))
            Text("\(race.Circuit.circuitName), \(race.locality)").font(.callout).foregroundStyle(Theme.secondaryText)
            if let next = race.sessions.first(where: { $0.end > Date() }) {
                Card {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("\(next.kind.rawValue) starts in").font(.caption.bold()).foregroundStyle(Theme.secondaryText)
                        Countdown(target: next.start)
                    }
                }
                .padding(.top, 6)
            }
        }
    }

    private func load() async {
        let done = (race.raceDate ?? .distantFuture) < Date()
        if done || race.sessions.contains(where: { $0.kind == .qualifying && $0.end < Date() }) {
            results = try? await Jolpica.results(season: race.season, round: race.round)
            quali = try? await Jolpica.qualifying(season: race.season, round: race.round)
            if race.isSprintWeekend { sprint = try? await Jolpica.sprint(season: race.season, round: race.round) }
        }
        if let lat = race.Circuit.Location?.lat, let lon = race.Circuit.Location?.long,
           race.weekendStart.timeIntervalSinceNow < 14 * 86400, race.weekendEnd > Date() {
            forecast = (try? await ForecastDay.load(lat: lat, lon: lon, from: race.weekendStart, to: race.raceDate ?? race.weekendStart)) ?? []
        }
        if done, let year = Int(race.season), year >= 2023 {
            let sessions = (try? await OpenF1.sessions(year: year)) ?? []
            replaySession = sessions.first { s in
                s.session_name == "Race" && abs((s.start ?? .distantPast).timeIntervalSince(race.raceDate ?? .distantFuture)) < 6 * 3600
            }
        }
    }
}

struct ForecastDay: Identifiable {
    var date: Date
    var code: Int
    var max: Double
    var min: Double
    var rainChance: Int
    var id: Date { date }

    var symbol: String {
        switch code {
        case 0: "sun.max.fill"
        case 1, 2: "cloud.sun.fill"
        case 3: "cloud.fill"
        case 45, 48: "cloud.fog.fill"
        case 51...67, 80...82: "cloud.rain.fill"
        case 71...77, 85, 86: "cloud.snow.fill"
        case 95...99: "cloud.bolt.rain.fill"
        default: "cloud.fill"
        }
    }

    /// Free forecast from Open-Meteo (no key needed), in the circuit's local days.
    static func load(lat: String, lon: String, from: Date, to: Date) async throws -> [ForecastDay] {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.timeZone = TimeZone(identifier: "UTC")
        let url = URL.api("https://api.open-meteo.com/v1/forecast", [
            ("latitude", "=", lat), ("longitude", "=", lon),
            ("daily", "=", "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max"),
            ("timezone", "=", "auto"), ("start_date", "=", f.string(from: from)), ("end_date", "=", f.string(from: to))
        ])
        let v = try await HTTP.shared.json(url, maxAge: 1800)
        let d = v["daily"]
        let days = d["time"].elements.compactMap(\.string)
        return days.enumerated().compactMap { i, s in
            guard let date = f.date(from: s) else { return nil }
            return ForecastDay(date: date, code: d["weather_code"][i].int ?? 3, max: d["temperature_2m_max"][i].double ?? 0,
                               min: d["temperature_2m_min"][i].double ?? 0, rainChance: d["precipitation_probability_max"][i].int ?? 0)
        }
    }
}

enum Flags {
    static let codes: [String: String] = [
        "Australia": "AU", "China": "CN", "Japan": "JP", "Bahrain": "BH", "Saudi Arabia": "SA", "USA": "US",
        "United States": "US", "Italy": "IT", "Monaco": "MC", "Spain": "ES", "Canada": "CA", "Austria": "AT",
        "UK": "GB", "United Kingdom": "GB", "Great Britain": "GB", "Belgium": "BE", "Hungary": "HU", "Netherlands": "NL",
        "Azerbaijan": "AZ", "Singapore": "SG", "Mexico": "MX", "Brazil": "BR", "Qatar": "QA", "UAE": "AE",
        "United Arab Emirates": "AE", "Abu Dhabi": "AE", "France": "FR", "Germany": "DE", "Portugal": "PT",
        "Russia": "RU", "Turkey": "TR", "Vietnam": "VN", "South Africa": "ZA", "Argentina": "AR", "Thailand": "TH", "Korea": "KR",
        "British": "GB", "Dutch": "NL", "German": "DE", "Spanish": "ES", "French": "FR", "Italian": "IT", "Monegasque": "MC",
        "Mexican": "MX", "Australian": "AU", "Finnish": "FI", "Canadian": "CA", "Japanese": "JP", "Thai": "TH", "Chinese": "CN",
        "Danish": "DK", "American": "US", "New Zealander": "NZ", "Brazilian": "BR", "Argentine": "AR", "Argentinian": "AR",
        "Swiss": "CH", "Austrian": "AT", "Belgian": "BE", "Polish": "PL", "Swedish": "SE", "Russian": "RU", "Indian": "IN"
    ]

    static func emoji(forCountry name: String) -> String {
        guard let code = codes[name] else { return "🏁" }
        return code.unicodeScalars.compactMap { UnicodeScalar(127397 + $0.value) }.map(String.init).joined()
    }
}
