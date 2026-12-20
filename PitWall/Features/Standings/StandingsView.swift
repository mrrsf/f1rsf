import SwiftUI
import Charts

struct StandingsView: View {
    @Environment(SeasonStore.self) private var season
    @Environment(AppSettings.self) private var settings
    @State private var mode = 0
    @State private var progression: [Jolpica.Race] = []

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    Picker("", selection: $mode) { Text("Drivers").tag(0); Text("Teams").tag(1) }
                        .pickerStyle(.segmented)
                    if season.isLoading && season.driverStandings.isEmpty { LoadingCard() }
                    Group {
                        if mode == 0 { drivers } else { teams }
                        if !progression.isEmpty {
                            SectionHeader(title: "Title fight")
                            Card { PointsProgressionChart(races: progression, mode: mode) }
                        }
                    }
                    .spoilerGuard(settings.spoilerFree)
                }
                .padding()
                .frame(maxWidth: 760).frame(maxWidth: .infinity)
            }
            .background(Theme.background)
            .navigationTitle("Standings \(season.season)")
            .refreshable { await season.load(force: true) }
            .task { if progression.isEmpty { progression = (try? await Jolpica.seasonResults()) ?? [] } }
        }
    }

    private var drivers: some View {
        let leader = season.driverStandings.first?.pointsValue ?? 1
        return VStack(spacing: 6) {
            ForEach(season.driverStandings) { s in
                NavigationLink { DriverDetailView(driver: s.Driver, constructor: s.team) } label: {
                    StandingRow(position: s.positionText ?? s.position ?? "–", title: s.Driver.fullName, subtitle: s.team?.name ?? "",
                                points: s.pointsValue, wins: Int(s.wins) ?? 0, fraction: s.pointsValue / max(1, leader),
                                color: season.color(for: s.team), favorite: settings.isFavorite(code: s.Driver.code),
                                headshot: season.headshot(for: s.Driver.code))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var teams: some View {
        let leader = season.constructorStandings.first?.pointsValue ?? 1
        return VStack(spacing: 6) {
            ForEach(season.constructorStandings) { s in
                NavigationLink { TeamDetailView(constructor: s.Constructor) } label: {
                    StandingRow(position: s.positionText ?? s.position ?? "–", title: s.Constructor.name, subtitle: s.Constructor.nationality ?? "",
                                points: s.pointsValue, wins: Int(s.wins) ?? 0, fraction: s.pointsValue / max(1, leader),
                                color: season.color(for: s.Constructor), favorite: settings.favoriteTeamId == s.Constructor.constructorId,
                                headshot: nil)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct StandingRow: View {
    var position: String
    var title: String
    var subtitle: String
    var points: Double
    var wins: Int
    var fraction: Double
    var color: Color
    var favorite: Bool
    var headshot: URL?

    var body: some View {
        HStack(spacing: 12) {
            Text(position).font(.system(.title3, design: .rounded).weight(.heavy)).frame(width: 30)
            if let headshot {
                AsyncImage(url: headshot) { $0.resizable().scaledToFit() } placeholder: { Color.clear }
                    .frame(width: 38, height: 38).background(color.opacity(0.3), in: Circle()).clipShape(Circle())
            } else {
                TeamStripe(color: color)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text(title).font(.callout.weight(.semibold)).lineLimit(1)
                    if favorite { Image(systemName: "star.fill").font(.caption2).foregroundStyle(Theme.yellow) }
                }
                GeometryReader { g in
                    Capsule().fill(color.gradient).frame(width: max(4, g.size.width * fraction))
                }
                .frame(height: 4)
                Text(subtitle + (wins > 0 ? " · \(wins) win\(wins == 1 ? "" : "s")" : "")).font(.caption2).foregroundStyle(Theme.secondaryText)
            }
            Text(points.formatted(.number.precision(.fractionLength(0...1))))
                .font(.system(.title3, design: .rounded).weight(.bold)).monospacedDigit()
        }
        .padding(12)
        .background(favorite ? Theme.cardRaised : Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(favorite ? color.opacity(0.6) : Theme.hairline))
    }
}

/// Cumulative points per round for the top five, drawn with Swift Charts.
struct PointsProgressionChart: View {
    var races: [Jolpica.Race]
    var mode: Int
    @Environment(SeasonStore.self) private var season

    struct Point: Identifiable { var name: String; var round: Int; var points: Double; var id: String { "\(name)-\(round)" } }

    var body: some View {
        let pts = points()
        let top = Set(pts.filter { $0.round == pts.map(\.round).max() }.sorted { $0.points > $1.points }.prefix(5).map(\.name))
        Chart(pts.filter { top.contains($0.name) }) { p in
            LineMark(x: .value("Round", p.round), y: .value("Points", p.points))
                .foregroundStyle(by: .value("Name", p.name))
                .interpolationMethod(.monotone)
        }
        .chartForegroundStyleScale(domain: Array(top).sorted(), range: Array(top).sorted().map { colorFor($0) })
        .chartLegend(position: .bottom)
        .frame(height: 220)
    }

    private func colorFor(_ name: String) -> Color {
        if mode == 1 { return season.color(for: season.constructorStandings.first { $0.Constructor.name == name }?.Constructor) }
        return season.color(for: season.driverStandings.first { $0.Driver.familyName == name }?.team)
    }

    private func points() -> [Point] {
        var totals: [String: Double] = [:]
        var out: [Point] = []
        for race in races.sorted(by: { $0.roundNumber < $1.roundNumber }) {
            for r in race.Results ?? [] {
                let key = mode == 0 ? r.Driver.familyName : (r.Constructor?.name ?? "")
                totals[key, default: 0] += r.pointsValue
            }
            for (k, v) in totals { out.append(Point(name: k, round: race.roundNumber, points: v)) }
        }
        return out
    }
}
