import Foundation
import CoreGraphics
import Observation

/// Values ordered by time, with fast "latest at time t" lookups.
struct TimeSeries<T> {
    private(set) var times: [TimeInterval] = []
    private(set) var values: [T] = []

    init(_ items: [(Date, T)] = []) {
        let sorted = items.sorted { $0.0 < $1.0 }
        times = sorted.map { $0.0.timeIntervalSinceReferenceDate }
        values = sorted.map(\.1)
    }

    /// Index of the last element at or before `t`.
    func index(atOrBefore t: Date) -> Int? {
        let x = t.timeIntervalSinceReferenceDate
        var lo = 0, hi = times.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if times[mid] <= x { lo = mid + 1 } else { hi = mid }
        }
        return lo == 0 ? nil : lo - 1
    }

    func latest(at t: Date) -> T? { index(atOrBefore: t).map { values[$0] } }
    func all(upTo t: Date) -> ArraySlice<T> { values[..<((index(atOrBefore: t) ?? -1) + 1)] }
    var isEmpty: Bool { times.isEmpty }
}

/// Replays any past session (2023 onward) with exact car positions, using free OpenF1 data.
@MainActor
@Observable
final class ReplayEngine {
    let session: OpenF1.Session
    let state = SessionState()

    var isPlaying = false
    /// Out of the app: keep the timing up to date but don't download positions or car data nobody can see.
    @ObservationIgnored var timingOnly = false
    var speed: Double = 1 { didSet { positions.setSpeed(speed, playing: isPlaying) } }
    var currentTime: Date
    var startTime: Date
    var endTime: Date
    var loadingText: String? = "Loading session…"
    var selectedDriver: String? {
        get { selectedDrivers.first }
        set { selectedDrivers = newValue.map { [$0] } ?? [] }
    }
    /// Drivers whose car data is shown. Two when a team is highlighted.
    var selectedDrivers: [String] = [] {
        didSet {
            guard oldValue != selectedDrivers else { return }
            if telemetryChunks.count > 60 { telemetryChunks.removeAll() }
            updateTelemetry()
        }
    }
    @ObservationIgnored private var retryTelemetry: Date?

    @ObservationIgnored let positions: ReplayPositions
    @ObservationIgnored private var tickTask: Task<Void, Never>?
    @ObservationIgnored private var loadedChunks: Set<Int> = []
    @ObservationIgnored private var loadingChunks: Set<Int> = []
    @ObservationIgnored private var telemetryChunks: [String: TimeSeries<OpenF1.CarData>] = [:]
    @ObservationIgnored private var loadingTelemetry: Set<String> = []

    // Session-wide data
    @ObservationIgnored private var positionSeries: [String: TimeSeries<Int>] = [:]
    @ObservationIgnored private var intervalSeries: [String: TimeSeries<OpenF1.Interval>] = [:]
    @ObservationIgnored private var lapsByDriver: [String: [OpenF1.Lap]] = [:]
    @ObservationIgnored private var lapEnds: [String: [(end: Date, lap: OpenF1.Lap)]] = [:]
    @ObservationIgnored private var pitTimes: [String: [(date: Date, pit: OpenF1.Pit)]] = [:]
    @ObservationIgnored private var stintsByDriver: [String: [OpenF1.Stint]] = [:]
    @ObservationIgnored private var pitsByDriver: [String: [OpenF1.Pit]] = [:]
    @ObservationIgnored private var raceControl = TimeSeries<OpenF1.RaceControl>()
    @ObservationIgnored private var radios = TimeSeries<OpenF1.TeamRadio>()
    @ObservationIgnored private var weather = TimeSeries<OpenF1.Weather>()
    @ObservationIgnored private var totalLaps: Int?
    /// Bumped on every seek so prefetching for an old position stops early.
    @ObservationIgnored private var generation = 0

    init(session: OpenF1.Session) {
        self.session = session
        let start = session.start ?? Date()
        startTime = start
        endTime = session.end ?? start.addingTimeInterval(7200)
        currentTime = start
        positions = ReplayPositions(start: start)
        state.positionProvider = positions
        state.positionsAreExact = true
        state.isRace = session.isRace
        state.title = session.country_name.map { "\($0)" } ?? "Replay"
        state.sessionName = session.session_name
        state.subtitle = "\(session.circuit_short_name ?? "") · \(session.year) · Replay"
    }

    func load() async {
        let sk = session.session_key
        AppLog.add("replay", "Loading \(state.title) \(session.session_name) \(session.year) (session \(sk))")
        do {
            loadingText = "Loading drivers…"
            let drivers = try await OpenF1.drivers(session: sk)
            var d: [String: DriverInfo] = [:]
            for x in drivers {
                d[String(x.driver_number)] = DriverInfo(number: String(x.driver_number), tla: x.name_acronym ?? "\(x.driver_number)",
                                                        fullName: x.full_name ?? "", teamName: x.team_name ?? "",
                                                        teamColorHex: x.team_colour ?? "888888",
                                                        headshotURL: x.headshot_url.flatMap(URL.init(string:)))
            }
            state.drivers = d

            loadingText = "Loading the track…"
            if let key = session.circuit_key {
                state.circuit = await CircuitLoader.load(circuitKey: key, year: session.year, sessionKey: sk)
            }

            loadingText = "Loading timing…"
            let pos: [OpenF1.Position] = try await OpenF1.sessionWide("position", session: sk)
            positionSeries = Dictionary(grouping: pos, by: { String($0.driver_number) })
                .mapValues { TimeSeries($0.compactMap { p in OpenF1.date(p.date).map { ($0, p.position) } }) }
            let laps: [OpenF1.Lap] = try await OpenF1.sessionWide("laps", session: sk)
            lapsByDriver = Dictionary(grouping: laps, by: { String($0.driver_number) }).mapValues { $0.sorted { $0.lap_number < $1.lap_number } }
            lapEnds = lapsByDriver.mapValues { list in
                list.compactMap { l in
                    guard let s = OpenF1.date(l.date_start), let d = l.lap_duration else { return nil }
                    return (s.addingTimeInterval(d), l)
                }
            }
            if session.isRace {
                let ints: [OpenF1.Interval] = try await OpenF1.sessionWide("intervals", session: sk)
                intervalSeries = Dictionary(grouping: ints, by: { String($0.driver_number) })
                    .mapValues { TimeSeries($0.compactMap { i in OpenF1.date(i.date).map { ($0, i) } }) }
            }
            loadingText = "Loading strategy…"
            let stints: [OpenF1.Stint] = try await OpenF1.sessionWide("stints", session: sk)
            stintsByDriver = Dictionary(grouping: stints, by: { String($0.driver_number) }).mapValues { $0.sorted { $0.stint_number < $1.stint_number } }
            let pits: [OpenF1.Pit] = try await OpenF1.sessionWide("pit", session: sk)
            pitsByDriver = Dictionary(grouping: pits, by: { String($0.driver_number) })
            pitTimes = pitsByDriver.mapValues { $0.compactMap { p in OpenF1.date(p.date).map { ($0, p) } }.sorted { $0.0 < $1.0 } }
            loadingText = "Loading race control, radio and weather…"
            let rc: [OpenF1.RaceControl] = try await OpenF1.sessionWide("race_control", session: sk)
            raceControl = TimeSeries(rc.compactMap { m in OpenF1.date(m.date).map { ($0, m) } })
            let tr: [OpenF1.TeamRadio] = (try? await OpenF1.sessionWide("team_radio", session: sk)) ?? []
            radios = TimeSeries(tr.compactMap { m in OpenF1.date(m.date).map { ($0, m) } })
            let w: [OpenF1.Weather] = (try? await OpenF1.sessionWide("weather", session: sk)) ?? []
            weather = TimeSeries(w.compactMap { m in OpenF1.date(m.date).map { ($0, m) } })
            if session.isRace { totalLaps = laps.map(\.lap_number).max() }
            // Lap timing lets the map place cars while their GPS chunk is still downloading (e.g. after a skip).
            positions.setLapTable(lapEnds.mapValues { $0.map { e in (start: e.end.timeIntervalSinceReferenceDate - (e.lap.lap_duration ?? 0), dur: e.lap.lap_duration ?? 0) } },
                                  path: state.circuit.map(TrackPath.init))

            // Start a little before the lights for races, or at the start for other sessions.
            if session.isRace, let firstLap = laps.filter({ $0.lap_number == 1 }).compactMap({ OpenF1.date($0.date_start) }).min() {
                startTime = firstLap.addingTimeInterval(-300) // includes the grid and formation lap
                currentTime = firstLap.addingTimeInterval(-20)
            }
            if let last = laps.compactMap({ l -> Date? in
                guard let s = OpenF1.date(l.date_start) else { return nil }
                return s.addingTimeInterval(l.lap_duration ?? 0)
            }).max() { endTime = last.addingTimeInterval(120) }
            positions.seek(to: currentTime)
            loadingText = "Loading car positions…"
            await ensureChunks(around: currentTime)
            loadingText = nil
            refresh()
        } catch {
            loadingText = nil
            state.errorText = error.localizedDescription
            AppLog.add("replay", "ERROR loading \(session.session_key): \(error.localizedDescription)")
        }
    }

    // MARK: Playback

    func play() {
        isPlaying = true
        positions.setSpeed(speed, playing: true)
        tickTask?.cancel()
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                self.currentTime = self.positions.renderDate()
                if self.currentTime >= self.endTime { self.pause(); return }
                self.refresh()
                if !self.timingOnly { Task { await self.ensureChunks(around: self.currentTime) } }
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
        }
    }

    func pause() {
        isPlaying = false
        positions.setSpeed(speed, playing: false)
        tickTask?.cancel()
    }

    func seek(to date: Date) {
        generation += 1
        AppLog.add("replay", "Seek to \(Int(date.timeIntervalSince(startTime)))s")
        currentTime = min(max(date, startTime), endTime)
        positions.seek(to: currentTime)
        refresh()
        if !timingOnly { Task { await ensureChunks(around: currentTime) } }
    }

    func skip(_ seconds: TimeInterval) { seek(to: currentTime.addingTimeInterval(seconds)) }

    /// Jumps to the start of a lap (by the leader's timing).
    func lapStart(_ lap: Int) -> Date? {
        let starts = lapsByDriver.values.compactMap { $0.first { $0.lap_number == lap }.flatMap { OpenF1.date($0.date_start) } }
        return starts.min()
    }

    func jump(toLap lap: Int) {
        if let first = lapStart(lap) { seek(to: first) }
    }

    private let chunkLength: TimeInterval = 60

    /// Loads the GPS chunk for the current minute first, then prefetches ahead (more at higher speeds).
    private func ensureChunks(around t: Date) async {
        let gen = generation
        let idx = Int(t.timeIntervalSince(startTime) / chunkLength)
        let ahead = min(12, 2 + Int(speed / 4))
        for i in idx...(idx + ahead) where i >= 0 {
            if gen != generation { break }
            if loadedChunks.contains(i) || loadingChunks.contains(i) { continue }
            let from = startTime.addingTimeInterval(Double(i) * chunkLength)
            if from > endTime { break }
            loadingChunks.insert(i)
            do {
                let pts = try await OpenF1.location(session: session.session_key, from: from, to: from.addingTimeInterval(chunkLength + 1))
                positions.add(pts)
                loadedChunks.insert(i)
                state.errorText = nil
            } catch {
                state.errorText = "Car positions: \(error.localizedDescription)"
                AppLog.add("replay", "ERROR car positions chunk \(i): \(error.localizedDescription)")
            }
            loadingChunks.remove(i)
        }

    }

    private func updateTelemetry() {
        if timingOnly { return }
        var shown: [String: CarTelemetry] = [:]
        let minute = Int(currentTime.timeIntervalSince(startTime) / 60)
        for d in selectedDrivers {
            guard let driver = Int(d) else { continue }
            let key = "\(d)-\(minute)"
            if let series = telemetryChunks[key], let i = series.index(atOrBefore: currentTime),
               currentTime.timeIntervalSinceReferenceDate - series.times[i] < 2 {
                let c = series.values[i]
                shown[d] = CarTelemetry(speed: c.speed ?? -1, rpm: c.rpm ?? 0,
                                        gear: c.n_gear ?? -1, throttle: c.throttle ?? -1, brake: c.brake ?? -1,
                                        brakeForce: Self.brakeForce(series, i), drsOpen: (c.drs ?? 0) >= 10)
            }
            loadTelemetry(driver, minute: minute, key: key)
        }
        state.telemetry = shown
        state.hasTelemetry = !shown.isEmpty
    }

    /// From how quickly the speed falls between the samples either side, about half a second.
    static func brakeForce(_ series: TimeSeries<OpenF1.CarData>, _ i: Int) -> Double? {
        guard (series.values[i].brake ?? 0) > 0 else { return nil }
        let a = max(0, i - 1), b = min(series.values.count - 1, i + 1), gap = series.times[b] - series.times[a]
        guard gap > 0.1, gap < 1.5, let before = series.values[a].speed, let after = series.values[b].speed else { return nil }
        return min(7, max(0, (before - after) / 3.6 / gap / 9.81))
    }

    private func loadTelemetry(_ driver: Int, minute: Int, key: String) {
        guard telemetryChunks[key] == nil, retryTelemetry.map({ $0 <= Date() }) ?? true,
              loadingTelemetry.insert(key).inserted else { return }
        let from = startTime.addingTimeInterval(Double(minute) * 60 - 1)
        Task { [weak self] in
            guard let self else { return }
            defer { loadingTelemetry.remove(key) }
            do {
                let data = try await OpenF1.carData(session: session.session_key, driver: driver,
                                                     from: from, to: from.addingTimeInterval(62))
                telemetryChunks[key] = TimeSeries(data.compactMap { c in
                    guard c.driver_number == driver, let date = OpenF1.date(c.date) else { return nil }
                    return (date, c)
                })
                updateTelemetry()
            } catch {
                retryTelemetry = Date().addingTimeInterval(8)
            }
        }
    }

    // MARK: Building the snapshot at the current time

    private func refresh() {
        let t = currentTime
        var rows: [TimingRow] = []
        var overallBest = Double.infinity
        var bestHolder: String?
        for (num, _) in state.drivers {
            var r = TimingRow(number: num)
            r.position = positionSeries[num]?.latest(at: t) ?? 99
            let done = (lapEnds[num] ?? []).filter { $0.end <= t }.map(\.lap)
            r.laps = done.count
            if let last = done.last {
                r.lastLap = Format.lapTime(last.lap_duration)
                r.sectors = [last.duration_sector_1, last.duration_sector_2, last.duration_sector_3].map {
                    SectorInfo(time: $0.map { String(format: "%.3f", $0) } ?? "")
                }
                r.speedTrap = last.st_speed.map { String(Int($0)) } ?? ""
            }
            let best = done.compactMap(\.lap_duration).min()
            r.bestLap = Format.lapTime(best)
            if let best, best < overallBest { overallBest = best; bestHolder = num }
            if let last = done.last?.lap_duration, let best, last <= best { r.lastLapPersonalBest = true }
            if let i = intervalSeries[num]?.latest(at: t) {
                r.gapToLeader = i.gap_to_leader?.display ?? ""
                r.interval = i.interval?.display ?? ""
            }
            let currentLap = done.count + 1
            r.stints = (stintsByDriver[num] ?? []).filter { ($0.lap_start ?? 1) <= currentLap }.map { s in
                StintInfo(compound: TyreCompound(s.compound),
                          laps: (s.tyre_age_at_start ?? 0) + max(0, min(currentLap, s.lap_end ?? currentLap) - (s.lap_start ?? 1)),
                          isNew: (s.tyre_age_at_start ?? 0) == 0)
            }
            let pits = (pitTimes[num] ?? []).filter { $0.date <= t }
            r.pitStops = pits.count
            if let lastPit = pits.last {
                r.inPit = t.timeIntervalSince(lastPit.0) < (lastPit.1.lane_duration ?? lastPit.1.pit_duration ?? 25)
            }
            if !session.isRace, best == nil, r.position == 99 { continue }
            rows.append(r)
        }
        if let bestHolder, let i = rows.firstIndex(where: { $0.number == bestHolder }) { rows[i].bestLapOverall = true }
        // Practice/qualifying: gap to fastest lap.
        if !session.isRace, overallBest < .infinity {
            for i in rows.indices {
                if let b = Format.seconds(rows[i].bestLap) { rows[i].gapToLeader = b == overallBest ? "" : Format.gap(b - overallBest) }
            }
        }
        state.rows = rows.sorted { ($0.position, $0.number) < ($1.position, $1.number) }
        let leaderLaps = rows.map(\.laps).max() ?? 0
        state.currentLap = session.isRace ? min(leaderLaps + 1, totalLaps ?? .max) : nil
        state.totalLaps = totalLaps

        let messages = raceControl.all(upTo: t)
        state.flag = Self.flag(from: messages)
        state.raceControl = messages.enumerated().map { i, m in
            RaceControlMessage(id: "\(i)", date: OpenF1.date(m.date) ?? t, lap: m.lap_number, category: m.category ?? "",
                               flag: m.flag, message: m.message, driverNumber: m.driver_number.map(String.init))
        }.reversed()
        state.radios = radios.all(upTo: t).enumerated().compactMap { i, r in
            guard let url = URL(string: r.recording_url) else { return nil }
            return RadioClip(id: "\(i)", date: OpenF1.date(r.date) ?? t, driverNumber: String(r.driver_number), url: url)
        }.reversed()
        if let w = weather.latest(at: t) {
            state.weather = WeatherInfo(airTemp: w.air_temperature, trackTemp: w.track_temperature, humidity: w.humidity,
                                        pressure: w.pressure, rainfall: (w.rainfall ?? 0) > 0, windSpeed: w.wind_speed,
                                        windDirection: w.wind_direction)
        }
        state.clockRemaining = endTime.timeIntervalSince(t)
        state.clockRunning = false

        updateTelemetry()
    }

    static func flag(from messages: ArraySlice<OpenF1.RaceControl>) -> TrackFlag {
        var f = TrackFlag.green
        for m in messages {
            let text = m.message.uppercased()
            if m.flag == "CHEQUERED" { f = .chequered }
            else if m.flag == "RED" { f = .red }
            else if text.contains("VIRTUAL SAFETY CAR ENDING") { f = .vscEnding }
            else if text.contains("VIRTUAL SAFETY CAR DEPLOYED") { f = .vsc }
            else if text.contains("SAFETY CAR DEPLOYED") { f = .safetyCar }
            else if text.contains("SAFETY CAR IN THIS LAP") { f = .safetyCar }
            else if (m.flag == "GREEN" || m.flag == "CLEAR") && (m.scope == "Track") { f = .green }
            else if text.contains("TRACK CLEAR") && f != .chequered { f = .green }
        }
        return f
    }
}

/// Exact replay positions with a playback clock that runs independently of SwiftUI updates.
final class ReplayPositions: PositionProvider {
    private var series: [String: (t: [TimeInterval], p: [CGPoint])] = [:]
    private var anchorWall = Date()
    private var anchorPlay: Date
    private var speed: Double = 1
    private var playing = false
    private let lock = NSLock()
    private var laps: [String: [(start: TimeInterval, dur: Double)]] = [:]
    private var path: TrackPath?

    var isExact: Bool { true }

    func setLapTable(_ table: [String: [(start: TimeInterval, dur: Double)]], path: TrackPath?) {
        lock.lock(); defer { lock.unlock() }
        laps = table.mapValues { $0.filter { $0.dur > 0 }.sorted { $0.start < $1.start } }
        self.path = path
    }

    /// Where a car should be from lap timing alone (used until its GPS data arrives).
    private func estimate(_ num: String, _ x: TimeInterval) -> CGPoint? {
        guard let path, let list = laps[num],
              let l = list.last(where: { $0.start <= x }), x < l.start + l.dur else { return nil }
        return path.point(atFraction: (x - l.start) / l.dur)
    }

    init(start: Date) { anchorPlay = start }

    func setSpeed(_ s: Double, playing p: Bool) {
        lock.lock(); defer { lock.unlock() }
        anchorPlay = currentUnlocked()
        anchorWall = Date()
        speed = s
        playing = p
    }

    func seek(to date: Date) {
        lock.lock(); defer { lock.unlock() }
        anchorPlay = date
        anchorWall = Date()
    }

    private func currentUnlocked() -> Date {
        playing ? anchorPlay.addingTimeInterval(Date().timeIntervalSince(anchorWall) * speed) : anchorPlay
    }

    func renderDate() -> Date { lock.lock(); defer { lock.unlock() }; return currentUnlocked() }

    func add(_ pts: [OpenF1.Location]) {
        let grouped = Dictionary(grouping: pts.filter { !($0.x == 0 && $0.y == 0) }, by: { String($0.driver_number) })
        lock.lock(); defer { lock.unlock() }
        for (num, list) in grouped {
            var merged = zip(series[num]?.t ?? [], series[num]?.p ?? []).map { ($0, $1) }
            merged += list.compactMap { l in OpenF1.date(l.date).map { ($0.timeIntervalSinceReferenceDate, CGPoint(x: l.x, y: l.y)) } }
            merged.sort { $0.0 < $1.0 }
            series[num] = (merged.map(\.0), merged.map(\.1))
        }
    }

    func positions(at date: Date) -> [String: CGPoint] {
        lock.lock(); defer { lock.unlock() }
        let x = date.timeIntervalSinceReferenceDate
        var out: [String: CGPoint] = [:]
        for num in Set(series.keys).union(laps.keys) {
            guard let s = series[num] else { if let e = estimate(num, x) { out[num] = e }; continue }
            var lo = 0, hi = s.t.count
            while lo < hi { let m = (lo + hi) / 2; if s.t[m] <= x { lo = m + 1 } else { hi = m } }
            let i = lo - 1
            // No GPS near this time yet (still downloading, or a gap): fall back to lap timing.
            guard i >= 0, x - s.t[i] <= 10 else { if let e = estimate(num, x) { out[num] = e }; continue }
            if i + 1 < s.t.count {
                let f = (x - s.t[i]) / max(0.001, s.t[i + 1] - s.t[i])
                let a = s.p[i], b = s.p[i + 1]
                out[num] = CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f)
            } else {
                out[num] = s.p[i]
            }
        }
        return out
    }
}
