import SwiftUI

struct ResultTable: View {
    var results: [Jolpica.Result]
    @Environment(SeasonStore.self) private var season
    @Environment(AppSettings.self) private var settings
    @State private var expanded = false

    var body: some View {
        let shown = expanded ? results : Array(results.prefix(10))
        Card(padding: 0) {
            VStack(spacing: 0) {
                ForEach(shown) { r in
                    HStack(spacing: 10) {
                        Text(r.positionText ?? r.position ?? "–").font(.system(.callout, design: .rounded).weight(.heavy))
                            .frame(width: 26).foregroundStyle(r.positionValue <= 3 ? Theme.yellow : .white)
                        TeamStripe(color: season.color(for: r.Constructor))
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 4) {
                                Text(r.Driver.familyName).font(.callout.weight(.semibold))
                                if settings.isFavorite(code: r.Driver.code) { Image(systemName: "star.fill").font(.caption2).foregroundStyle(Theme.yellow) }
                                if r.FastestLap?.rank == "1" { Image(systemName: "stopwatch.fill").font(.caption2).foregroundStyle(Theme.purple) }
                            }
                            Text(r.Constructor?.name ?? "").font(.caption2).foregroundStyle(Theme.secondaryText)
                        }
                        Spacer()
                        if let g = r.positionsGained, g != 0 {
                            Text(g > 0 ? "▲\(g)" : "▼\(-g)").font(.caption2.bold()).foregroundStyle(g > 0 ? Theme.green : Theme.accent)
                        }
                        Text(r.displayTime).font(.caption.monospacedDigit()).foregroundStyle(Theme.secondaryText).lineLimit(1)
                            .frame(minWidth: 70, alignment: .trailing)
                        Text(r.pointsValue > 0 ? "+\(r.points ?? "")" : "").font(.caption.bold()).frame(width: 32, alignment: .trailing)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    Divider().overlay(Theme.hairline)
                }
                if results.count > 10 {
                    Button(expanded ? "Show less" : "Show all \(results.count)") { withAnimation { expanded.toggle() } }
                        .font(.callout.weight(.semibold)).padding(10)
                }
            }
        }
    }
}

struct QualifyingTable: View {
    var results: [Jolpica.QualifyingResult]
    @Environment(SeasonStore.self) private var season
    var body: some View {
        Card(padding: 0) {
            VStack(spacing: 0) {
                ForEach(results) { r in
                    HStack(spacing: 10) {
                        Text(r.position ?? "–").font(.system(.callout, design: .rounded).weight(.heavy)).frame(width: 26)
                        TeamStripe(color: season.color(for: r.Constructor))
                        Text(r.Driver.familyName).font(.callout.weight(.semibold))
                        Spacer()
                        ForEach([r.Q1, r.Q2, r.Q3], id: \.self) { q in
                            Text(q ?? "").font(.caption2.monospacedDigit()).foregroundStyle(q == r.best ? .white : Theme.secondaryText)
                                .frame(width: 62, alignment: .trailing)
                        }
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    Divider().overlay(Theme.hairline)
                }
            }
        }
    }
}

struct ResultsBrowserView: View {
    @Environment(SeasonStore.self) private var season
    var body: some View {
        List {
            if season.pastRaces.isEmpty { Text("No results yet this season").foregroundStyle(Theme.secondaryText) }
            ForEach(season.pastRaces.reversed()) { race in
                NavigationLink { RaceWeekendView(race: race) } label: {
                    HStack {
                        Text(Flags.emoji(forCountry: race.country))
                        VStack(alignment: .leading) {
                            Text(race.raceName).font(.callout.weight(.semibold))
                            Text("Round \(race.round) · \(race.raceDate?.formatted(date: .abbreviated, time: .omitted) ?? "")")
                                .font(.caption).foregroundStyle(Theme.secondaryText)
                        }
                    }
                }
            }
        }
        .navigationTitle("Results")
    }
}
