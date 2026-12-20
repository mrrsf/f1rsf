import SwiftUI
import Charts

struct DriversListView: View {
    @Environment(SeasonStore.self) private var season
    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 10)], spacing: 10) {
                ForEach(season.driverStandings) { s in
                    NavigationLink { DriverDetailView(driver: s.Driver, constructor: s.team) } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .top) {
                                Text(s.Driver.permanentNumber ?? "").font(.system(size: 30, weight: .heavy, design: .rounded))
                                    .foregroundStyle(season.color(for: s.team))
                                Spacer()
                                AsyncImage(url: season.headshot(for: s.Driver.code)) { $0.resizable().scaledToFit() } placeholder: { Color.clear }
                                    .frame(width: 54, height: 54)
                            }
                            Text(s.Driver.givenName).font(.caption).foregroundStyle(Theme.secondaryText)
                            Text(s.Driver.familyName).font(.headline)
                            Text(s.team?.name ?? "").font(.caption2).foregroundStyle(season.color(for: s.team))
                        }
                        .padding(12)
                        .background(LinearGradient(colors: [season.color(for: s.team).opacity(0.25), Theme.card], startPoint: .topTrailing, endPoint: .bottomLeading),
                                    in: RoundedRectangle(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding()
            SectionHeader(title: "Teams").padding(.horizontal)
            VStack(spacing: 6) {
                ForEach(season.constructorStandings) { c in
                    NavigationLink { TeamDetailView(constructor: c.Constructor) } label: {
                        HStack { TeamStripe(color: season.color(for: c.Constructor)); Text(c.Constructor.name).font(.headline); Spacer(); Image(systemName: "chevron.right").foregroundStyle(Theme.secondaryText) }
                            .padding(14).background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal).padding(.bottom)
        }
        .background(Theme.background)
        .navigationTitle("Drivers & teams")
    }
}

struct DriverDetailView: View {
    let driver: Jolpica.Driver
    let constructor: Jolpica.Constructor?
    @Environment(SeasonStore.self) private var season
    @Environment(AppSettings.self) private var settings
    @State private var races: [Jolpica.Race] = []
    @State private var careerWins: Int?
    @State private var careerPoles: Int?

    private var results: [(round: Int, race: String, r: Jolpica.Result)] {
        races.compactMap { race in race.Results?.first.map { (race.roundNumber, race.shortName, $0) } }
    }

    var body: some View {
        let color = season.color(for: constructor)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(driver.permanentNumber ?? "").font(.system(size: 54, weight: .heavy, design: .rounded)).foregroundStyle(color)
                        Text(driver.givenName).font(.title3)
                        Text(driver.familyName.uppercased()).font(.largeTitle.weight(.heavy))
                        Text("\(Flags.emoji(forCountry: driver.nationality ?? "")) \(driver.nationality ?? "") · \(constructor?.name ?? "")")
                            .font(.callout).foregroundStyle(Theme.secondaryText)
                    }
                    Spacer()
                    AsyncImage(url: season.headshot(for: driver.code)) { $0.resizable().scaledToFit() } placeholder: { Color.clear }
                        .frame(width: 120, height: 120)
                }
                .padding()
                .background(LinearGradient(colors: [color.opacity(0.35), Theme.card], startPoint: .topTrailing, endPoint: .bottomLeading),
                            in: RoundedRectangle(cornerRadius: 22))

                let standing = season.driverStandings.first { $0.Driver.driverId == driver.driverId }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 10) {
                    stat("Position", standing.map { "P\($0.positionText ?? $0.position ?? "–")" } ?? "–")
                    stat("Points", standing?.points ?? "–")
                    stat("Wins", standing?.wins ?? "–")
                    stat("Podiums", "\(results.filter { $0.r.positionValue <= 3 }.count)")
                    stat("Best finish", results.map(\.r.positionValue).min().map { "P\($0)" } ?? "–")
                    stat("Avg finish", avgFinish)
                    stat("Career wins", careerWins.map(String.init) ?? "…")
                    stat("Career poles", careerPoles.map(String.init) ?? "…")
                    stat("DNFs", "\(results.filter { !($0.r.status ?? "").contains("Finished") && !($0.r.status ?? "").hasPrefix("+") && !($0.r.status ?? "").contains("Lap") }.count)")
                }
                .spoilerGuard(settings.spoilerFree)

                if !results.isEmpty {
                    SectionHeader(title: "Finishing positions this season")
                    Card {
                        Chart(results, id: \.round) { item in
                            BarMark(x: .value("Round", item.round), y: .value("Position", max(0, 21 - item.r.positionValue)))
                                .foregroundStyle(item.r.positionValue == 1 ? Theme.yellow.gradient : color.gradient)
                        }
                        .chartYAxis {
                            AxisMarks(values: [20, 15, 10, 5, 0]) { v in
                                AxisValueLabel { if let i = v.as(Int.self) { Text("P\(21 - i)") } }
                                AxisGridLine()
                            }
                        }
                        .frame(height: 180)
                    }
                    .spoilerGuard(settings.spoilerFree)
                    SectionHeader(title: "Race by race")
                    Card(padding: 0) {
                        VStack(spacing: 0) {
                            ForEach(results, id: \.round) { item in
                                HStack {
                                    Text("R\(item.round)").font(.caption.bold()).foregroundStyle(Theme.secondaryText).frame(width: 34, alignment: .leading)
                                    Text(item.race).font(.callout)
                                    Spacer()
                                    Text("Grid \(item.r.grid ?? "–")").font(.caption).foregroundStyle(Theme.secondaryText)
                                    Text(item.r.positionText ?? "").font(.callout.weight(.bold)).frame(width: 34, alignment: .trailing)
                                    Text("+\(item.r.points ?? "0")").font(.caption).foregroundStyle(Theme.secondaryText).frame(width: 36, alignment: .trailing)
                                }
                                .padding(.horizontal, 14).padding(.vertical, 8)
                                Divider().overlay(Theme.hairline)
                            }
                        }
                    }
                    .spoilerGuard(settings.spoilerFree)
                }
                HStack {
                    Button {
                        settings.favoriteDriverId = driver.driverId
                        settings.favoriteDriverCode = driver.code
                        settings.favoriteDriverNumber = driver.permanentNumber
                    } label: {
                        Label(settings.favoriteDriverId == driver.driverId ? "Your favourite driver" : "Make favourite",
                              systemImage: settings.favoriteDriverId == driver.driverId ? "star.fill" : "star")
                    }
                    .buttonStyle(.bordered).tint(Theme.yellow)
                    Spacer()
                    if let u = driver.url.flatMap(URL.init(string:)) { Link("Biography", destination: u).font(.callout) }
                }
            }
            .padding()
            .frame(maxWidth: 760).frame(maxWidth: .infinity)
        }
        .background(Theme.background)
        .navigationTitle(driver.familyName)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            races = (try? await Jolpica.driverResults(season: season.season.isEmpty ? "current" : season.season, driverId: driver.driverId)) ?? []
            careerWins = try? await Jolpica.careerCount(driverId: driver.driverId, kind: "results/1")
            careerPoles = try? await Jolpica.careerCount(driverId: driver.driverId, kind: "qualifying/1")
        }
    }

    private var avgFinish: String {
        let p = results.map(\.r.positionValue).filter { $0 < 99 }
        guard !p.isEmpty else { return "–" }
        return String(format: "%.1f", Double(p.reduce(0, +)) / Double(p.count))
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label.uppercased()).font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.secondaryText)
            Text(value).font(.system(.title3, design: .rounded).weight(.bold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
    }
}

struct TeamDetailView: View {
    let constructor: Jolpica.Constructor
    @Environment(SeasonStore.self) private var season
    @Environment(AppSettings.self) private var settings
    @State private var races: [Jolpica.Race] = []

    var body: some View {
        let color = season.color(for: constructor)
        let drivers = season.driverStandings.filter { $0.team?.constructorId == constructor.constructorId }
        let standing = season.constructorStandings.first { $0.Constructor.constructorId == constructor.constructorId }
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(constructor.name).font(.largeTitle.weight(.heavy))
                    Text("\(Flags.emoji(forCountry: constructor.nationality ?? "")) \(constructor.nationality ?? "")").foregroundStyle(Theme.secondaryText)
                    HStack(spacing: 20) {
                        VStack(alignment: .leading) { Text("POSITION").font(.caption2.bold()).foregroundStyle(Theme.secondaryText); Text("P\(standing?.position ?? "–")").font(.title.bold()) }
                        VStack(alignment: .leading) { Text("POINTS").font(.caption2.bold()).foregroundStyle(Theme.secondaryText); Text(standing?.points ?? "–").font(.title.bold()) }
                        VStack(alignment: .leading) { Text("WINS").font(.caption2.bold()).foregroundStyle(Theme.secondaryText); Text(standing?.wins ?? "–").font(.title.bold()) }
                    }
                    .spoilerGuard(settings.spoilerFree)
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(LinearGradient(colors: [color.opacity(0.4), Theme.card], startPoint: .topTrailing, endPoint: .bottomLeading), in: RoundedRectangle(cornerRadius: 22))

                SectionHeader(title: "Drivers")
                ForEach(drivers) { d in
                    NavigationLink { DriverDetailView(driver: d.Driver, constructor: constructor) } label: {
                        StandingRow(position: d.positionText ?? "–", title: d.Driver.fullName, subtitle: "#\(d.Driver.permanentNumber ?? "")",
                                    points: d.pointsValue, wins: Int(d.wins) ?? 0, fraction: 1, color: color,
                                    favorite: settings.isFavorite(code: d.Driver.code), headshot: season.headshot(for: d.Driver.code))
                    }
                    .buttonStyle(.plain)
                }
                if !races.isEmpty {
                    SectionHeader(title: "Points per race")
                    Card {
                        Chart(races) { race in
                            BarMark(x: .value("Round", race.roundNumber),
                                    y: .value("Points", (race.Results ?? []).reduce(0) { $0 + $1.pointsValue }))
                                .foregroundStyle(color.gradient)
                        }
                        .frame(height: 180)
                    }
                    .spoilerGuard(settings.spoilerFree)
                }
                Button {
                    settings.favoriteTeamId = constructor.constructorId
                    settings.favoriteTeamName = constructor.name
                } label: {
                    Label(settings.favoriteTeamId == constructor.constructorId ? "Your favourite team" : "Make favourite",
                          systemImage: settings.favoriteTeamId == constructor.constructorId ? "star.fill" : "star")
                }
                .buttonStyle(.bordered).tint(Theme.yellow)
            }
            .padding()
            .frame(maxWidth: 760).frame(maxWidth: .infinity)
        }
        .background(Theme.background)
        .navigationTitle(constructor.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { races = (try? await Jolpica.constructorResults(season: season.season.isEmpty ? "current" : season.season, constructorId: constructor.constructorId)) ?? [] }
    }
}
