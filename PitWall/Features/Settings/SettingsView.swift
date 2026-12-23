import SwiftUI

struct MoreView: View {
    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink { ReplayPickerView() } label: { Label("Replays", systemImage: "play.rectangle.fill") }
                    NavigationLink { LapCompareView() } label: { Label("Lap compare", systemImage: "chart.xyaxis.line") }
                    NavigationLink { ResultsBrowserView() } label: { Label("Results", systemImage: "list.number") }
                    NavigationLink { DriversListView() } label: { Label("Drivers & teams", systemImage: "person.2.fill") }
                    NavigationLink { ScheduleView() } label: { Label("Calendar", systemImage: "calendar") }
                }
                Section {
                    NavigationLink { SettingsView() } label: { Label("Settings", systemImage: "gearshape.fill") }
                }
            }
            .navigationTitle("More")
        }
    }
}

struct SettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(SeasonStore.self) private var season

    var body: some View {
        @Bindable var s = settings
        Form {
            Section("You") {
                Picker("Country", selection: $s.countryCode) {
                    ForEach(Broadcasters.countries, id: \.code) { Text($0.name).tag($0.code) }
                }
                Picker("Favourite team", selection: Binding(get: { s.favoriteTeamId ?? "" }, set: { id in
                    s.favoriteTeamId = id.isEmpty ? nil : id
                    s.favoriteTeamName = season.constructorStandings.first { $0.Constructor.constructorId == id }?.Constructor.name
                })) {
                    Text("None").tag("")
                    ForEach(season.constructorStandings) { Text($0.Constructor.name).tag($0.Constructor.constructorId) }
                }
                Picker("Favourite driver", selection: Binding(get: { s.favoriteDriverId ?? "" }, set: { id in
                    let d = season.driverStandings.first { $0.Driver.driverId == id }?.Driver
                    s.favoriteDriverId = id.isEmpty ? nil : id
                    s.favoriteDriverCode = d?.code
                    s.favoriteDriverNumber = d?.permanentNumber
                })) {
                    Text("None").tag("")
                    ForEach(season.driverStandings) { Text($0.Driver.fullName).tag($0.Driver.driverId) }
                }
            }
            Section {
                Toggle("Session reminders", isOn: Binding(get: { s.notificationsOn }, set: { on in
                    s.notificationsOn = on
                    Task {
                        if on { s.notificationsOn = await Notifications.requestPermission() }
                        await Notifications.reschedule(races: season.races, settings: s)
                    }
                }))
                if s.notificationsOn {
                    Picker("Remind me", selection: $s.notifyLeadMinutes) {
                        Text("At the start").tag(0); Text("5 min before").tag(5); Text("15 min before").tag(15)
                        Text("30 min before").tag(30); Text("1 hour before").tag(60)
                    }
                    Toggle("Practice sessions too", isOn: $s.notifyAllSessions)
                    Toggle("Race result alerts", isOn: $s.notifyResults)
                }
            } header: { Text("Notifications") }
            .onChange(of: s.notifyLeadMinutes) { _, _ in Task { await Notifications.reschedule(races: season.races, settings: s) } }
            .onChange(of: s.notifyAllSessions) { _, _ in Task { await Notifications.reschedule(races: season.races, settings: s) } }

            Section {
                Toggle("Spoiler-free mode", isOn: $s.spoilerFree)
                Picker("Speed", selection: $s.mph) { Text("mph").tag(true); Text("km/h").tag(false) }
                Toggle("Temperatures in °F", isOn: $s.fahrenheit)
            } header: { Text("Display") } footer: { Text("Spoiler-free blurs results and standings until you tap them.") }

            Section {
                NavigationLink { F1TVLoginView() } label: {
                    HStack {
                        Label("F1 TV (optional)", systemImage: "location.fill.viewfinder")
                        Spacer()
                        Text(settings.usableF1TVToken != nil ? "Exact positions" : "Off").foregroundStyle(Theme.secondaryText)
                    }
                }
            } header: { Text("Live map") } footer: {
                Text("Without F1 TV the live map estimates car positions from free timing data. Replays always use exact positions.")
            }

            Section("About") {
                Button("Run setup again") { s.onboarded = false }
                NavigationLink("Battery & heat") { PowerView() }
                NavigationLink("Diagnostics log") { LogView() }
                LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")
                Text("Personal, non-commercial app. Data: F1 live timing (livetiming.formula1.com), OpenF1 (openf1.org), Jolpica F1 (jolpi.ca), MultiViewer circuit maps and Open-Meteo weather. Not affiliated with Formula 1. F1 and Formula 1 are trademarks of Formula One Licensing B.V.")
                    .font(.caption).foregroundStyle(Theme.secondaryText)
            }
        }
        .navigationTitle("Settings")
    }
}
