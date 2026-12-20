import SwiftUI
import Observation

/// Season-wide data shared by several screens: calendar, standings, latest results, headshots.
@MainActor
@Observable
final class SeasonStore {
    var races: [Jolpica.Race] = []
    var driverStandings: [Jolpica.DriverStanding] = []
    var constructorStandings: [Jolpica.ConstructorStanding] = []
    var lastRace: Jolpica.Race?
    var season: String = ""
    var isLoading = false
    var error: String?
    /// Headshots and live team colours by three-letter code, from OpenF1's latest session.
    var headshots: [String: URL] = [:]
    var teamColorsByName: [String: String] = [:]

    var now = Date()

    func load(force: Bool = false) async {
        if isLoading || (!force && !races.isEmpty) { return }
        isLoading = true
        error = nil
        defer { isLoading = false }
        do {
            var r = try await Jolpica.schedule("current")
            // After the final race the "current" season may still be the old one; add next year's calendar if published.
            if let last = r.last?.raceDate, last < Date(), let y = Int(r.last?.season ?? "") {
                if let next = try? await Jolpica.schedule(String(y + 1)), !next.isEmpty { r += next }
            }
            races = r
            season = r.first?.season ?? ""
            async let ds = Jolpica.driverStandings()
            async let cs = Jolpica.constructorStandings()
            driverStandings = try await ds
            constructorStandings = try await cs
            if let done = pastRaces.last {
                lastRace = try? await Jolpica.results(season: done.season, round: done.round)
            }
        } catch {
            self.error = error.localizedDescription
        }
        if let drivers = try? await OpenF1.latestDrivers() {
            for d in drivers {
                if let code = d.name_acronym, let u = d.headshot_url.flatMap(URL.init(string:)) { headshots[code] = u }
                if let t = d.team_name, let c = d.team_colour { teamColorsByName[t.lowercased()] = c }
            }
        }
    }

    var pastRaces: [Jolpica.Race] { races.filter { ($0.raceDate ?? .distantFuture) < Date().addingTimeInterval(-3 * 3600) } }
    var upcomingRaces: [Jolpica.Race] { races.filter { $0.weekendEnd > Date() } }
    var nextRace: Jolpica.Race? { upcomingRaces.first }

    /// The next session that hasn't finished yet, across all weekends.
    var nextSession: Jolpica.WeekendSession? {
        races.flatMap(\.sessions).filter { $0.end > Date() }.min { $0.start < $1.start }
    }

    var liveSession: Jolpica.WeekendSession? {
        races.flatMap(\.sessions).first { $0.isLive }
    }

    func color(for constructor: Jolpica.Constructor?) -> Color {
        guard let c = constructor else { return .gray }
        if let hex = teamColorsByName.first(where: { key, _ in
            key.contains(c.name.lowercased()) || c.name.lowercased().contains(key)
        })?.value { return Color(hex: hex) }
        return Theme.team(c.constructorId)
    }

    func headshot(for code: String?) -> URL? { code.flatMap { headshots[$0.uppercased()] } }
}

struct Countdown: View {
    var target: Date
    var compact = false
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let s = max(0, Int(target.timeIntervalSince(ctx.date)))
            let d = s / 86400, h = (s % 86400) / 3600, m = (s % 3600) / 60, sec = s % 60
            if compact {
                Text(d > 0 ? "\(d)d \(h)h \(m)m" : String(format: "%02d:%02d:%02d", h, m, sec))
                    .monospacedDigit()
            } else {
                HStack(spacing: 14) {
                    unit(d, "DAYS"); unit(h, "HRS"); unit(m, "MIN"); unit(sec, "SEC")
                }
            }
        }
    }
    private func unit(_ v: Int, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(String(format: "%02d", v)).font(.system(size: 30, weight: .bold, design: .rounded)).monospacedDigit()
            Text(label).font(.caption2.weight(.semibold)).foregroundStyle(Theme.secondaryText)
        }
    }
}
