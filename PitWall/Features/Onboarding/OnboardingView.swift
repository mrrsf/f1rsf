import SwiftUI

struct OnboardingView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(SeasonStore.self) private var season
    @State private var page = 0
    @State private var teams: [Jolpica.Constructor] = []
    @State private var drivers: [(Jolpica.Driver, Jolpica.Constructor?)] = []

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                welcome.tag(0)
                country.tag(1)
                units.tag(2)
                team.tag(3)
                driver.tag(4)
                alerts.tag(5)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .animation(.snappy, value: page)

            HStack {
                if page > 0 { Button("Back") { page -= 1 }.foregroundStyle(Theme.secondaryText) }
                Spacer()
                HStack(spacing: 6) {
                    ForEach(0..<6) { i in Capsule().fill(i == page ? Theme.accent : .white.opacity(0.2)).frame(width: i == page ? 18 : 6, height: 6) }
                }
                Spacer()
                Button(page == 5 ? "Done" : (page == 3 && settings.favoriteTeamId == nil) || (page == 4 && settings.favoriteDriverId == nil) ? "Skip" : "Next") {
                    if page == 5 { finish() } else { page += 1 }
                }
                .font(.headline).foregroundStyle(Theme.accent)
            }
            .padding(.horizontal, 24).padding(.vertical, 16)
        }
        .background(Theme.background.ignoresSafeArea())
        .task { await loadGrid() }
    }

    private var welcome: some View {
        VStack(spacing: 20) {
            Spacer()
            ZStack {
                RoundedRectangle(cornerRadius: 30, style: .continuous).fill(Theme.accent.gradient).frame(width: 110, height: 110)
                Image(systemName: "flag.checkered").font(.system(size: 50, weight: .bold)).foregroundStyle(.white)
            }
            Text("Pit Wall").font(.system(size: 40, weight: .heavy, design: .rounded))
            Text("Live track map, timing, team radio, replays and everything else F1. All free, all yours.")
                .multilineTextAlignment(.center).foregroundStyle(Theme.secondaryText).padding(.horizontal, 40)
            Spacer()
            Button { page = 1 } label: { Text("Set up in 30 seconds").font(.headline).frame(maxWidth: 320).padding(.vertical, 14) }
                .buttonStyle(.borderedProminent).tint(Theme.accent)
            Spacer().frame(height: 20)
        }
    }

    private var country: some View {
        VStack(alignment: .leading, spacing: 12) {
            title("Where do you watch from?", "So the Watch tab links to the right official broadcasters.")
            List(Broadcasters.countries, id: \.code) { c in
                Button {
                    settings.countryCode = c.code
                } label: {
                    HStack {
                        Text(c.code == "OTHER" ? "🌍" : flag(c.code))
                        Text(c.name)
                        Spacer()
                        if settings.countryCode == c.code { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
                    }
                }
                .tint(.primary)
            }
            .scrollContentBackground(.hidden)
        }
    }

    private var units: some View {
        VStack(alignment: .leading, spacing: 12) {
            title("Speed in mph or km/h?", "For car speeds everywhere in the app. You can change it in Settings.")
            HStack(spacing: 12) {
                ForEach([true, false], id: \.self) { mph in
                    Button { settings.mph = mph } label: {
                        VStack(spacing: 6) {
                            Text(mph ? "205" : "330").font(.system(size: 40, weight: .heavy, design: .rounded))
                            Text(mph ? "mph" : "km/h").font(.headline)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 26)
                        .background(settings.mph == mph ? Theme.accent.opacity(0.35) : Theme.card, in: RoundedRectangle(cornerRadius: 16))
                    }.buttonStyle(.plain)
                }
            }.padding(.horizontal).frame(maxWidth: 520)
            Spacer()
        }
    }

    private var team: some View {
        VStack(alignment: .leading, spacing: 12) {
            title("Favourite team?", "We'll highlight them everywhere. You can change it later.")
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                    ForEach(teams) { t in
                        let sel = settings.favoriteTeamId == t.constructorId
                        Button {
                            settings.favoriteTeamId = sel ? nil : t.constructorId
                            settings.favoriteTeamName = sel ? nil : t.name
                        } label: {
                            HStack {
                                TeamStripe(color: season.color(for: t))
                                Text(t.name).font(.callout.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
                                Spacer()
                                if sel { Image(systemName: "checkmark.circle.fill") }
                            }
                            .padding(14).frame(height: 62)
                            .background(sel ? season.color(for: t).opacity(0.35) : Theme.card, in: RoundedRectangle(cornerRadius: 14))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
                if teams.isEmpty { LoadingCard(text: "Loading teams…") }
            }
        }
    }

    private var driver: some View {
        let sorted = drivers.sorted { a, b in
            let fa = a.1?.constructorId == settings.favoriteTeamId, fb = b.1?.constructorId == settings.favoriteTeamId
            return fa != fb ? fa : a.0.familyName < b.0.familyName
        }
        return VStack(alignment: .leading, spacing: 12) {
            title("Favourite driver?", "Their dot glows on the map and their results come first.")
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                    ForEach(sorted, id: \.0.driverId) { item in
                        let (d, c) = item
                        let sel = settings.favoriteDriverId == d.driverId
                        Button {
                            settings.favoriteDriverId = sel ? nil : d.driverId
                            settings.favoriteDriverCode = sel ? nil : d.code
                            settings.favoriteDriverNumber = sel ? nil : d.permanentNumber
                        } label: {
                            HStack(spacing: 8) {
                                AsyncImage(url: season.headshot(for: d.code)) { $0.resizable().scaledToFit() } placeholder: {
                                    Text(d.permanentNumber ?? "").font(.headline)
                                }
                                .frame(width: 40, height: 40).background(season.color(for: c).opacity(0.3), in: Circle()).clipShape(Circle())
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(d.familyName).font(.callout.weight(.semibold))
                                    Text(c?.name ?? "").font(.caption2).foregroundStyle(Theme.secondaryText).lineLimit(1)
                                }
                                Spacer()
                                if sel { Image(systemName: "star.fill").foregroundStyle(Theme.yellow) }
                            }
                            .padding(10)
                            .background(sel ? season.color(for: c).opacity(0.35) : Theme.card, in: RoundedRectangle(cornerRadius: 14))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
                if drivers.isEmpty { LoadingCard(text: "Loading drivers…") }
            }
        }
    }

    private var alerts: some View {
        @Bindable var s = settings
        return VStack(alignment: .leading, spacing: 12) {
            title("Never miss lights out", "Reminders are local to your phone. No account, no tracking.")
            Form {
                Toggle("Session reminders", isOn: Binding(get: { s.notificationsOn }, set: { on in
                    s.notificationsOn = on
                    if on { Task { s.notificationsOn = await Notifications.requestPermission() } }
                }))
                if s.notificationsOn {
                    Picker("Remind me", selection: $s.notifyLeadMinutes) {
                        Text("At the start").tag(0); Text("5 min before").tag(5); Text("15 min before").tag(15)
                        Text("30 min before").tag(30); Text("1 hour before").tag(60)
                    }
                    Toggle("Practice sessions too", isOn: $s.notifyAllSessions)
                    Toggle("Tell me the race result", isOn: $s.notifyResults)
                }
                Section {
                    Toggle("Spoiler-free mode", isOn: $s.spoilerFree)
                } footer: {
                    Text("Blurs results and standings until you tap, for when you watch races later.")
                }
            }
            .scrollContentBackground(.hidden)
        }
    }

    private func title(_ t: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(t).font(.largeTitle.weight(.heavy))
            Text(sub).foregroundStyle(Theme.secondaryText)
        }
        .padding(.horizontal).padding(.top, 30)
    }

    private func flag(_ code: String) -> String {
        code.unicodeScalars.compactMap { UnicodeScalar(127397 + $0.value) }.map(String.init).joined()
    }

    private func loadGrid() async {
        await season.load()
        if !season.driverStandings.isEmpty {
            drivers = season.driverStandings.map { ($0.Driver, $0.team) }
            teams = season.constructorStandings.map(\.Constructor)
        }
        if teams.isEmpty { teams = (try? await Jolpica.constructors()) ?? [] }
        if drivers.isEmpty { drivers = ((try? await Jolpica.drivers()) ?? []).map { ($0, nil) } }
    }

    private func finish() {
        if !settings.unitsChosen { settings.mph = settings.mph }
        settings.onboarded = true
        Task { await Notifications.reschedule(races: season.races, settings: settings) }
    }
}
