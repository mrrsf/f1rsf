import SwiftUI

struct HomeView: View {
    @Binding var tab: RootTab
    @Environment(SeasonStore.self) private var season
    @Environment(AppSettings.self) private var settings

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    hero
                    if season.isLoading && season.races.isEmpty { LoadingCard() }
                    if let e = season.error, season.races.isEmpty { ErrorCard(text: e) { Task { await season.load(force: true) } } }
                    favoriteCard
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 14)], spacing: 14) {
                        lastRaceCard
                        standingsCard
                    }
                    quickActions
                }
                .padding()
                .frame(maxWidth: 900).frame(maxWidth: .infinity)
            }
            .background(Theme.background)
            .navigationTitle("Pit Wall")
            .refreshable { await season.load(force: true) }
            .navigationDestination(for: Jolpica.Race.self) { RaceWeekendView(race: $0) }
        }
    }

    @ViewBuilder private var hero: some View {
        if let live = season.liveSession {
            Button { tab = .live } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Circle().fill(.white).frame(width: 8, height: 8).symbolEffect(.pulse)
                            Text("LIVE NOW").font(.caption.weight(.heavy)).tracking(1.5)
                        }
                        Text("\(live.race.shortName) \(live.kind.rawValue)").font(.title2.weight(.heavy))
                        Text("Open the live map and timing").font(.callout).opacity(0.85)
                    }
                    Spacer()
                    Image(systemName: "chevron.right.circle.fill").font(.largeTitle)
                }
                .padding(20)
                .foregroundStyle(.white)
                .background(LinearGradient(colors: [Theme.accent, Color(hex: "7A0300")], startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            }
            .buttonStyle(.plain)
        } else if let next = season.nextSession {
            NavigationLink(value: next.race) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(Flags.emoji(forCountry: next.race.country)).font(.largeTitle)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("UP NEXT · ROUND \(next.race.round)").font(.caption.weight(.heavy)).tracking(1.2).opacity(0.8)
                            Text(next.race.raceName).font(.title3.weight(.heavy))
                        }
                    }
                    Text("\(next.kind.rawValue) · \(next.start.formatted(.dateTime.weekday(.wide).hour().minute()))")
                        .font(.callout.weight(.semibold)).opacity(0.9)
                    Countdown(target: next.start)
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .foregroundStyle(.white)
                .background(
                    LinearGradient(colors: [settings.favoriteTeamId != nil ? settings.favoriteTeamColor.opacity(0.85) : Theme.accent, Color(hex: "1A1A24")],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder private var favoriteCard: some View {
        if let id = settings.favoriteDriverId, let s = season.driverStandings.first(where: { $0.Driver.driverId == id }) {
            NavigationLink { DriverDetailView(driver: s.Driver, constructor: s.team) } label: {
                Card {
                    HStack(spacing: 14) {
                        AsyncImage(url: season.headshot(for: s.Driver.code)) { $0.resizable().scaledToFit() } placeholder: { Color.clear }
                            .frame(width: 64, height: 64).background(season.color(for: s.team).opacity(0.3), in: Circle()).clipShape(Circle())
                        VStack(alignment: .leading, spacing: 3) {
                            Text("YOUR DRIVER").font(.caption2.weight(.heavy)).tracking(1.2).foregroundStyle(Theme.secondaryText)
                            Text(s.Driver.fullName).font(.headline)
                            Text(s.team?.name ?? "").font(.caption).foregroundStyle(season.color(for: s.team))
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("P\(s.positionText ?? s.position ?? "–")").font(.system(.title, design: .rounded).weight(.heavy))
                            Text("\(s.points) pts").font(.caption).foregroundStyle(Theme.secondaryText)
                        }
                        .spoilerGuard(settings.spoilerFree)
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder private var lastRaceCard: some View {
        if let race = season.lastRace, let results = race.Results, results.count >= 3 {
            NavigationLink(value: race) {
                Card {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader(title: "Last race", trailing: race.shortName)
                        HStack(alignment: .bottom, spacing: 8) {
                            podium(results[1], height: 62, place: 2)
                            podium(results[0], height: 84, place: 1)
                            podium(results[2], height: 48, place: 3)
                        }
                        .spoilerGuard(settings.spoilerFree)
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }

    private func podium(_ r: Jolpica.Result, height: CGFloat, place: Int) -> some View {
        VStack(spacing: 6) {
            AsyncImage(url: season.headshot(for: r.Driver.code)) { $0.resizable().scaledToFit() } placeholder: {
                Text(r.Driver.tla).font(.caption.bold())
            }
            .frame(width: 46, height: 46).background(season.color(for: r.Constructor).opacity(0.3), in: Circle()).clipShape(Circle())
            Text(r.Driver.tla).font(.caption.weight(.heavy))
            RoundedRectangle(cornerRadius: 8).fill(season.color(for: r.Constructor).gradient)
                .frame(height: height)
                .overlay(Text("\(place)").font(.title2.weight(.heavy)))
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var standingsCard: some View {
        if !season.driverStandings.isEmpty {
            Button { tab = .standings } label: {
                Card {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeader(title: "Championship", trailing: "After round \(season.pastRaces.count)")
                        VStack(spacing: 8) {
                            ForEach(season.driverStandings.prefix(5)) { s in
                                HStack(spacing: 10) {
                                    Text(s.positionText ?? "").font(.callout.weight(.heavy)).frame(width: 22)
                                    TeamStripe(color: season.color(for: s.team))
                                    Text(s.Driver.familyName).font(.callout.weight(.semibold))
                                    if settings.isFavorite(code: s.Driver.code) { Image(systemName: "star.fill").font(.caption2).foregroundStyle(Theme.yellow) }
                                    Spacer()
                                    Text(s.points).font(.callout.monospacedDigit().weight(.bold))
                                }
                            }
                        }
                        .spoilerGuard(settings.spoilerFree)
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }

    private var quickActions: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
            NavigationLink { ReplayPickerView() } label: { action("Replays", "play.rectangle.fill") }
            NavigationLink { LapCompareView() } label: { action("Lap compare", "chart.xyaxis.line") }
            NavigationLink { ResultsBrowserView() } label: { action("Results", "list.number") }
            Button { tab = .watch } label: { action("Watch", "play.tv.fill") }.accessibilityIdentifier("home.watch")
        }
        .buttonStyle(.plain)
    }

    private func action(_ t: String, _ icon: String) -> some View {
        HStack {
            Image(systemName: icon).foregroundStyle(Theme.accent)
            Text(t).font(.callout.weight(.semibold))
            Spacer()
        }
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
    }
}
