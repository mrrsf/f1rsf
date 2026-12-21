import Foundation
import CoreGraphics
import Observation

/// Connects to the official live timing feed and turns it into a `SessionState`.
@MainActor
@Observable
final class LiveTimingStore {
    let state = SessionState()
    private(set) var isRunning = false

    @ObservationIgnored private var client: LiveTimingClient?
    @ObservationIgnored private var raw: [String: JSONValue] = [:]
    @ObservationIgnored private let estimator = EstimatedPositions()
    @ObservationIgnored private let exact = BufferedPositions()
    @ObservationIgnored private var loadedCircuitKey: Int?
    @ObservationIgnored private var reconnectAttempts = 0
    @ObservationIgnored private var rowsDirty = false
    @ObservationIgnored private var flushTask: Task<Void, Never>?

    func start(token: String?) {
        guard !isRunning else { return }
        isRunning = true
        reconnectAttempts = 0
        state.reset()
        state.statusText = "Connecting to live timing…"
        AppLog.add("live", "Connecting (F1 TV token: \(token == nil ? "no" : "yes"))")
        state.positionProvider = estimator
        state.providerVersion += 1
        connect(token: token)
    }

    func stop() {
        isRunning = false
        client?.stop()
        client = nil
        flushTask?.cancel()
        state.isConnected = false
    }

    private func connect(token: String?) {
        let c = LiveTimingClient(token: token) { [weak self] event in
            Task { @MainActor in self?.handle(event, token: token) }
        }
        client = c
        Task { await c.start() }
    }

    private func handle(_ event: LiveTimingClient.Event, token: String?) {
        switch event {
        case .status(let s):
            state.statusText = s
            AppLog.add("live", s)
            if s == "Connected" { state.isConnected = true; reconnectAttempts = 0 }
        case .snapshot(let snap):
            raw = snap.object ?? [:]
            for topic in raw.keys.sorted(by: { order($0) < order($1) }) { process(topic, date: Date()) }
            flushRows()
        case .update(let topic, let data, let date):
            if topic == "Position" || topic == "CarData" {
                raw[topic] = data
            } else if var existing = raw[topic] {
                existing.merge(data)
                raw[topic] = existing
            } else {
                raw[topic] = data
            }
            process(topic, date: date, patch: data)
        case .closed(let error):
            state.isConnected = false
            guard isRunning else { return }
            reconnectAttempts += 1
            let delay = min(30.0, pow(2.0, Double(reconnectAttempts)))
            state.statusText = error.map { "Disconnected (\($0.localizedDescription)). Retrying…" } ?? "Feed closed. Retrying…"
            AppLog.add("live", "ERROR " + state.statusText)
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                guard let self, self.isRunning else { return }
                self.connect(token: token)
            }
        }
    }

    /// Process topics in an order where dependencies come first.
    private func order(_ topic: String) -> Int {
        ["SessionInfo": 0, "DriverList": 1, "TimingData": 2, "TimingAppData": 3][topic] ?? 10
    }

    private func process(_ topic: String, date: Date, patch: JSONValue? = nil) {
        guard let v = raw[topic] else { return }
        switch topic {
        case "SessionInfo": parseSessionInfo(v)
        case "SessionStatus":
            state.sessionStatus = v["Status"].string ?? state.sessionStatus
            AppLog.add("live", "Session status: \(state.sessionStatus)")
        case "DriverList": parseDrivers(v)
        case "TimingData":
            estimator.update(timing: v, patch: patch, now: Date())
            scheduleRows()
        case "TimingAppData", "TimingStats": scheduleRows()
        case "TrackStatus": state.flag = TrackFlag(code: v["Status"].string)
        case "LapCount":
            state.currentLap = v["CurrentLap"].int
            state.totalLaps = v["TotalLaps"].int ?? state.totalLaps
        case "ExtrapolatedClock":
            if let r = v["Remaining"].string, let secs = Format.seconds(r) {
                state.clockRemaining = secs
                state.clockAt = OpenF1.date(v["Utc"].string).map { min($0, Date()) } ?? Date()
                state.clockRunning = v["Extrapolating"].bool ?? false
            }
        case "RaceControlMessages": parseRaceControl(v)
        case "TeamRadio": parseRadio(v)
        case "WeatherData":
            state.weather = WeatherInfo(airTemp: v["AirTemp"].double, trackTemp: v["TrackTemp"].double,
                                        humidity: v["Humidity"].double, pressure: v["Pressure"].double,
                                        rainfall: (v["Rainfall"].double ?? 0) > 0, windSpeed: v["WindSpeed"].double,
                                        windDirection: v["WindDirection"].double)
        case "Position": parsePositions(v)
        case "CarData": parseCarData(v)
        default: break
        }
    }

    // MARK: Topics

    private func parseSessionInfo(_ v: JSONValue) {
        let meeting = v["Meeting"]
        state.title = meeting["Name"].string ?? "Live session"
        state.sessionName = v["Name"].string ?? ""
        state.subtitle = [meeting["Circuit"]["ShortName"].string, meeting["Country"]["Name"].string].compactMap { $0 }.joined(separator: " · ")
        let type = v["Type"].string ?? ""
        state.isRace = type == "Race" || state.sessionName.contains("Sprint") && !state.sessionName.contains("Qualifying")
        if let key = meeting["Circuit"]["Key"].int, key != loadedCircuitKey {
            loadedCircuitKey = key
            let year = Int((v["Path"].string ?? "").prefix(4)) ?? Calendar.current.component(.year, from: Date())
            Task {
                if let shape = await CircuitLoader.load(circuitKey: key, year: year) {
                    self.state.circuit = shape
                    self.estimator.setCircuit(shape)
                }
            }
        }
    }

    private func parseDrivers(_ v: JSONValue) {
        var out: [String: DriverInfo] = [:]
        for (num, d) in v.entries where Int(num) != nil {
            guard let tla = d["Tla"].string else { continue }
            out[num] = DriverInfo(number: num, tla: tla, fullName: d["FullName"].string ?? d["BroadcastName"].string ?? tla,
                                  teamName: d["TeamName"].string ?? "", teamColorHex: d["TeamColour"].string ?? "888888",
                                  headshotURL: d["HeadshotUrl"].string.flatMap(URL.init(string:)))
        }
        if !out.isEmpty { state.drivers = out }
    }

    private func scheduleRows() {
        rowsDirty = true
        guard flushTask == nil else { return }
        // Coalesce bursts of timing updates into at most 4 refreshes a second.
        flushTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            self?.flushTask = nil
            self?.flushRows()
        }
    }

    private func flushRows() {
        guard rowsDirty || state.rows.isEmpty else { return }
        rowsDirty = false
        let lines = raw["TimingData"]?["Lines"] ?? .null
        let app = raw["TimingAppData"]?["Lines"] ?? .null
        let stats = raw["TimingStats"]?["Lines"] ?? .null
        var rows: [TimingRow] = []
        for (num, l) in lines.entries where Int(num) != nil {
            var r = TimingRow(number: num)
            r.position = l["Position"].int ?? l["Line"].int ?? 99
            if let g = l["GapToLeader"].string {
                r.gapToLeader = g
                r.interval = l["IntervalToPositionAhead"]["Value"].string ?? ""
            } else {
                // Qualifying and practice: gaps per part live in Stats.
                let s = l["Stats"].elements.last { !($0["TimeDiffToFastest"].string ?? "").isEmpty }
                r.gapToLeader = s?["TimeDiffToFastest"].string ?? ""
                r.interval = s?["TimeDifftoPositionAhead"].string ?? ""
            }
            r.lastLap = l["LastLapTime"]["Value"].string ?? ""
            r.lastLapPersonalBest = l["LastLapTime"]["PersonalFastest"].bool ?? false
            r.lastLapOverallBest = l["LastLapTime"]["OverallFastest"].bool ?? false
            r.bestLap = l["BestLapTime"]["Value"].string ?? ""
            if r.bestLap.isEmpty { r.bestLap = l["BestLapTimes"].elements.compactMap { $0["Value"].string }.last { !$0.isEmpty } ?? "" }
            r.bestLapOverall = stats[num]["PersonalBestLapTime"]["Position"].int == 1
            r.laps = l["NumberOfLaps"].int ?? 0
            r.pitStops = l["NumberOfPitStops"].int ?? 0
            r.inPit = l["InPit"].bool ?? false
            r.pitOut = l["PitOut"].bool ?? false
            r.retired = l["Retired"].bool ?? false
            r.stopped = l["Stopped"].bool ?? false
            r.knockedOut = l["KnockedOut"].bool ?? false
            r.speedTrap = l["Speeds"]["ST"]["Value"].string ?? ""
            r.sectors = l["Sectors"].elements.map { s in
                SectorInfo(time: s["Value"].string ?? "", personalBest: s["PersonalFastest"].bool ?? false,
                           overallBest: s["OverallFastest"].bool ?? false,
                           segments: s["Segments"].elements.map { Self.segment($0["Status"].int ?? 0) })
            }
            r.stints = app[num]["Stints"].elements.map {
                StintInfo(compound: TyreCompound($0["Compound"].string), laps: $0["TotalLaps"].int ?? 0,
                          isNew: $0["New"].bool ?? false)
            }
            r.gridPosition = app[num]["GridPos"].int
            rows.append(r)
        }
        state.rows = rows.sorted { $0.position < $1.position }
    }

    static func segment(_ status: Int) -> SegmentState {
        switch status {
        case 0: .none
        case 2048: .yellow
        case 2049: .green
        case 2051: .purple
        case 2064: .pit
        default: status & 2048 != 0 ? .green : .none
        }
    }

    private func parseRaceControl(_ v: JSONValue) {
        state.raceControl = v["Messages"].elements.enumerated().compactMap { i, m in
            guard let text = m["Message"].string else { return nil }
            return RaceControlMessage(id: "\(i)", date: OpenF1.date(m["Utc"].string) ?? Date(), lap: m["Lap"].int,
                                      category: m["Category"].string ?? "", flag: m["Flag"].string, message: text,
                                      driverNumber: m["RacingNumber"].string)
        }.reversed()
        if let last = state.raceControl.first, last.flag == "CHEQUERED" { state.flag = .chequered }
    }

    private func parseRadio(_ v: JSONValue) {
        let path = raw["SessionInfo"]?["Path"].string ?? ""
        state.radios = v["Captures"].elements.enumerated().compactMap { i, c in
            guard let p = c["Path"].string, let num = c["RacingNumber"].string,
                  let url = URL(string: "https://livetiming.formula1.com/static/\(path)\(p)") else { return nil }
            return RadioClip(id: "\(i)-\(p)", date: OpenF1.date(c["Utc"].string) ?? Date(), driverNumber: num, url: url)
        }.reversed()
    }

    private func parsePositions(_ v: JSONValue) {
        let batches = v["Position"].elements
        guard !batches.isEmpty else { return }
        for b in batches {
            guard let ts = OpenF1.date(b["Timestamp"].string) else { continue }
            for (num, e) in b["Entries"].entries {
                guard let x = e["X"].double, let y = e["Y"].double, !(x == 0 && y == 0) else { continue }
                exact.add(driver: num, point: CGPoint(x: x, y: y), at: ts)
            }
        }
        if !state.positionsAreExact {
            state.positionsAreExact = true
            state.positionProvider = exact
            state.providerVersion += 1
        }
    }

    private func parseCarData(_ v: JSONValue) {
        guard let last = v["Entries"].elements.last else { return }
        var t = state.telemetry
        for (num, car) in last["Cars"].entries {
            let ch = car["Channels"]
            t[num] = CarTelemetry(speed: ch["2"].double ?? 0, rpm: ch["0"].double ?? 0, gear: ch["3"].int ?? 0,
                                  throttle: ch["4"].double ?? 0, brake: ch["5"].double ?? 0,
                                  drsOpen: (ch["45"].int ?? 0) >= 10)
        }
        state.telemetry = t
        state.hasTelemetry = true
    }
}

// MARK: - Position providers

/// Estimates where each car is from free timing data: the mini-sectors each car has completed
/// this lap, moving it smoothly between them at its recent lap pace. Good enough to follow the
/// race order and battles on the map without the paid GPS feed.
final class EstimatedPositions: PositionProvider {
    private struct Progress {
        var fraction: Double = 0      // lap fraction at `at`
        var at = Date()
        var lapSeconds: Double = 95
        var lastSegmentIndex = -1
        var inPit = false
        var out = false
    }
    private var progress: [String: Progress] = [:]
    private var segmentsPerLap = 24
    private var path: TrackPath?
    private let lock = NSLock()

    var isExact: Bool { false }

    func setCircuit(_ shape: CircuitShape) {
        lock.lock(); path = TrackPath(shape); lock.unlock()
    }

    func update(timing: JSONValue, patch: JSONValue?, now: Date) {
        lock.lock(); defer { lock.unlock() }
        let lines = timing["Lines"]
        // Only drivers mentioned in the patch changed (all of them on a snapshot).
        let changed = patch.map { $0["Lines"].entries.map(\.0) } ?? lines.entries.map(\.0)
        for num in changed where Int(num) != nil {
            let l = lines[num]
            let sectors = l["Sectors"].elements
            let all = sectors.flatMap { $0["Segments"].elements.map { $0["Status"].int ?? 0 } }
            if all.count > 6 { segmentsPerLap = all.count }
            var p = progress[num] ?? Progress()
            p.inPit = (l["InPit"].bool ?? false)
            p.out = (l["Retired"].bool ?? false) || (l["Stopped"].bool ?? false) || (l["KnockedOut"].bool ?? false)
            if let lap = Format.seconds(l["LastLapTime"]["Value"].string ?? ""), lap > 50, lap < 200 { p.lapSeconds = lap }
            let lastDone = all.lastIndex { $0 != 0 } ?? -1
            if lastDone != p.lastSegmentIndex {
                // Includes a new lap starting, when the segments reset to none done.
                p.fraction = Double(lastDone + 1) / Double(segmentsPerLap)
                p.at = now
                p.lastSegmentIndex = lastDone
            }
            progress[num] = p
        }
    }

    func renderDate() -> Date { Date() }

    func positions(at date: Date) -> [String: CGPoint] {
        lock.lock(); defer { lock.unlock() }
        guard let path else { return [:] }
        let step = 1.0 / Double(segmentsPerLap)
        var out: [String: CGPoint] = [:]
        for (num, p) in progress where !p.out {
            var f: Double
            if p.inPit {
                f = 0.995
            } else {
                let moved = date.timeIntervalSince(p.at) / p.lapSeconds
                // Don't run more than ~1.3 mini-sectors ahead of the last confirmed one.
                f = p.fraction + min(moved, step * 1.3)
            }
            if let pt = path.point(atFraction: f) { out[num] = pt }
        }
        return out
    }
}

/// Exact positions from the GPS feed (F1 TV token) or a replay, interpolated for smooth motion.
final class BufferedPositions: PositionProvider {
    private var samples: [String: [(Date, CGPoint)]] = [:]
    private var clockOffset: TimeInterval?   // wall clock minus feed clock
    private let lock = NSLock()
    /// Show the map slightly behind the newest sample so there is always something to interpolate to.
    var delay: TimeInterval = 1.2

    var isExact: Bool { true }

    func add(driver: String, point: CGPoint, at date: Date) {
        lock.lock(); defer { lock.unlock() }
        let offset = Date().timeIntervalSince(date)
        clockOffset = min(clockOffset ?? offset, offset)
        var s = samples[driver] ?? []
        if let last = s.last, last.0 >= date { return }
        s.append((date, point))
        if s.count > 60 { s.removeFirst(s.count - 60) }
        samples[driver] = s
    }

    func renderDate() -> Date { Date().addingTimeInterval(-(clockOffset ?? 0) - delay) }

    func positions(at date: Date) -> [String: CGPoint] {
        lock.lock(); defer { lock.unlock() }
        var out: [String: CGPoint] = [:]
        for (num, s) in samples {
            guard let first = s.first else { continue }
            if date <= first.0 { out[num] = first.1; continue }
            guard let i = s.lastIndex(where: { $0.0 <= date }) else { continue }
            if i + 1 < s.count {
                let a = s[i], b = s[i + 1]
                let t = date.timeIntervalSince(a.0) / max(0.001, b.0.timeIntervalSince(a.0))
                out[num] = CGPoint(x: a.1.x + (b.1.x - a.1.x) * t, y: a.1.y + (b.1.y - a.1.y) * t)
            } else {
                out[num] = s[i].1
            }
        }
        return out
    }
}
