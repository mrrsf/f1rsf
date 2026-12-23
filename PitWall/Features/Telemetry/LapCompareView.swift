import SwiftUI
import Charts

/// Compare two drivers' fastest laps from any session since 2023: speed, throttle, brake, gear.
struct LapCompareView: View {
    @State private var year = Calendar.current.component(.year, from: Date())
    @State private var sessions: [OpenF1.Session] = []
    @State private var sessionKey: Int?
    @State private var drivers: [OpenF1.Driver] = []
    @State private var a: Int?
    @State private var b: Int?
    @State private var traces: [Trace] = []
    @State private var loading = false
    @State private var error: String?

    struct Sample: Identifiable { var id = UUID(); var distance: Double; var speed: Double; var throttle: Double; var brake: Double; var gear: Int }
    struct Trace: Identifiable {
        var driver: OpenF1.Driver
        var lap: OpenF1.Lap
        var samples: [Sample]
        var id: Int { driver.driver_number }
        var name: String { driver.name_acronym ?? "\(driver.driver_number)" }
        var color: Color { Color(hex: driver.team_colour ?? "888888") }
    }

    var body: some View {
        Form {
            Section {
                Picker("Season", selection: $year) {
                    ForEach(Array((2023...Calendar.current.component(.year, from: Date())).reversed()), id: \.self) { Text(String($0)).tag($0) }
                }
                Picker("Session", selection: $sessionKey) {
                    Text("Choose…").tag(Int?.none)
                    ForEach(sessions) { s in Text("\(s.country_name ?? s.location ?? "") – \(s.session_name)").tag(Optional(s.session_key)) }
                }
                if !drivers.isEmpty {
                    Picker("Driver 1", selection: $a) {
                        Text("Choose…").tag(Int?.none)
                        ForEach(drivers) { Text($0.full_name ?? "").tag(Optional($0.driver_number)) }
                    }
                    Picker("Driver 2", selection: $b) {
                        Text("Choose…").tag(Int?.none)
                        ForEach(drivers) { Text($0.full_name ?? "").tag(Optional($0.driver_number)) }
                    }
                    Button { Task { await compare() } } label: { Label("Compare fastest laps", systemImage: "chart.xyaxis.line") }
                        .disabled(a == nil || b == nil || loading)
                }
            } footer: { Text("Free OpenF1 car data, sampled about 4 times a second.") }

            if loading { LoadingCard(text: "Loading telemetry…") }
            if let error { Text(error).foregroundStyle(Theme.yellow) }

            if traces.count == 2 {
                Section("Lap times") {
                    ForEach(traces) { t in
                        HStack {
                            TeamStripe(color: t.color)
                            Text(t.name).font(.headline)
                            Spacer()
                            Text(Format.lapTime(t.lap.lap_duration)).font(.callout.monospacedDigit().bold())
                        }
                        HStack {
                            ForEach([t.lap.duration_sector_1, t.lap.duration_sector_2, t.lap.duration_sector_3].indices, id: \.self) { i in
                                let s = [t.lap.duration_sector_1, t.lap.duration_sector_2, t.lap.duration_sector_3][i]
                                let other = traces.first { $0.id != t.id }
                                let o = other.map { [$0.lap.duration_sector_1, $0.lap.duration_sector_2, $0.lap.duration_sector_3][i] } ?? nil
                                VStack(alignment: .leading) {
                                    Text("S\(i + 1)").font(.caption2.bold()).foregroundStyle(Theme.secondaryText)
                                    Text(s.map { String(format: "%.3f", $0) } ?? "–").font(.caption.monospacedDigit())
                                        .foregroundStyle((s ?? 999) < (o ?? 999) ? Theme.purple : .white)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    if let d1 = traces[0].lap.lap_duration, let d2 = traces[1].lap.lap_duration {
                        Text("\(d1 < d2 ? traces[0].name : traces[1].name) is \(String(format: "%.3f", abs(d1 - d2)))s faster")
                            .font(.callout.weight(.semibold))
                    }
                }
                Section("Speed (\(AppSettings.shared.speedUnit))") { chart({ AppSettings.shared.speed($0.speed) }, height: 220) }
                Section("Throttle (%)") { chart({ $0.throttle }, height: 120) }
                Section("Brake") { chart({ $0.brake }, height: 90) }
                Section("Gear") { chart({ Double($0.gear) }, height: 110) }
            }
        }
        .navigationTitle("Lap compare")
        .task(id: year) {
            sessions = ((try? await OpenF1.sessions(year: year)) ?? []).filter { ($0.end ?? .distantFuture) < Date() }
                .sorted { ($0.start ?? .distantPast) > ($1.start ?? .distantPast) }
            sessionKey = nil
        }
        .onChange(of: sessionKey) { _, key in
            drivers = []; traces = []; a = nil; b = nil
            guard let key else { return }
            Task { drivers = ((try? await OpenF1.drivers(session: key)) ?? []).sorted { ($0.team_name ?? "") < ($1.team_name ?? "") } }
        }
    }

    private func chart(_ value: @escaping (Sample) -> Double, height: CGFloat) -> some View {
        Chart {
            ForEach(traces) { t in
                ForEach(t.samples) { s in
                    LineMark(x: .value("Distance (m)", s.distance), y: .value("Value", value(s)), series: .value("Driver", t.name))
                        .foregroundStyle(by: .value("Driver", t.name))
                        .lineStyle(StrokeStyle(lineWidth: 1.6))
                }
            }
        }
        .chartForegroundStyleScale(domain: traces.map(\.name), range: distinctColors())
        .frame(height: height)
    }


    /// Teammates share a colour, so lighten the second one.
    private func distinctColors() -> [Color] {
        guard traces.count == 2 else { return traces.map(\.color) }
        if traces[0].driver.team_colour == traces[1].driver.team_colour { return [traces[0].color, .white] }
        return traces.map(\.color)
    }

    private func compare() async {
        guard let sk = sessionKey, let a, let b else { return }
        loading = true; error = nil; traces = []
        defer { loading = false }
        do {
            var out: [Trace] = []
            for n in [a, b] {
                guard let d = drivers.first(where: { $0.driver_number == n }) else { continue }
                let laps = try await OpenF1.laps(session: sk, driver: n)
                guard let best = laps.filter({ ($0.lap_duration ?? 0) > 0 && !($0.is_pit_out_lap ?? false) }).min(by: { $0.lap_duration! < $1.lap_duration! }),
                      let start = OpenF1.date(best.date_start), let dur = best.lap_duration else { continue }
                let data = try await OpenF1.carData(session: sk, driver: n, from: start, to: start.addingTimeInterval(dur))
                var dist = 0.0
                var lastT: Date?
                var lastV = 0.0
                var samples: [Sample] = []
                for c in data {
                    guard let t = OpenF1.date(c.date) else { continue }
                    let v = (c.speed ?? 0) / 3.6
                    if let lt = lastT { dist += (v + lastV) / 2 * t.timeIntervalSince(lt) }
                    lastT = t; lastV = v
                    samples.append(Sample(distance: dist, speed: c.speed ?? 0, throttle: c.throttle ?? 0,
                                          brake: (c.brake ?? 0) > 0 ? 1 : 0, gear: c.n_gear ?? 0))
                }
                out.append(Trace(driver: d, lap: best, samples: samples))
            }
            if out.count < 2 { error = "Couldn't find a timed lap for both drivers in this session." }
            traces = out
        } catch {
            self.error = error.localizedDescription
        }
    }
}
