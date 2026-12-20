import Foundation

/// Loads a circuit outline in F1 timing coordinates (the same system as car positions).
/// Primary: one real lap of GPS positions from OpenF1 (free, and starts at the finish line,
/// which the estimated map relies on). Corners and the best rotation come from MultiViewer's
/// public circuit API when it's reachable. Results are cached on disk forever.
enum CircuitLoader {
    private static var memory: [Int: CircuitShape] = [:]

    private static func cacheURL(_ key: Int) -> URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("circuits", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("\(key).json")
    }

    @MainActor
    static func load(circuitKey: Int, year: Int, sessionKey: Int? = nil) async -> CircuitShape? {
        if let m = memory[circuitKey] { return m }
        if let d = try? Data(contentsOf: cacheURL(circuitKey)), let s = try? JSONDecoder().decode(CircuitShape.self, from: d) {
            memory[circuitKey] = s
            return s
        }
        let mv = await multiViewer(circuitKey: circuitKey, year: year)
        var shape = await openF1Lap(circuitKey: circuitKey, preferredSession: sessionKey)
        if var s = shape, let mv {
            s.rotation = mv.rotation
            s.corners = mv.corners
            shape = s
        }
        guard let result = shape ?? mv else { return nil }
        memory[circuitKey] = result
        if let d = try? JSONEncoder().encode(result) { try? d.write(to: cacheURL(circuitKey)) }
        return result
    }

    private static func multiViewer(circuitKey: Int, year: Int) async -> CircuitShape? {
        for y in [year, year - 1] {
            guard let url = URL(string: "https://api.multiviewer.app/api/v1/circuits/\(circuitKey)/\(y)"),
                  let v = try? await HTTP.shared.json(url, maxAge: 86400) else { continue }
            let xs = v["x"].elements.compactMap(\.double)
            let ys = v["y"].elements.compactMap(\.double)
            guard xs.count > 20, xs.count == ys.count else { continue }
            let corners = v["corners"].elements.compactMap { c -> CircuitShape.Corner? in
                guard let n = c["number"].int, let x = c["trackPosition"]["x"].double, let y = c["trackPosition"]["y"].double else { return nil }
                return .init(number: n, x: x, y: y)
            }
            return CircuitShape(xs: xs, ys: ys, rotation: v["rotation"].double ?? 0, corners: corners)
        }
        return nil
    }

    private static func openF1Lap(circuitKey: Int, preferredSession: Int?) async -> CircuitShape? {
        do {
            var sessionKey = preferredSession
            if sessionKey == nil {
                let sessions: [OpenF1.Session] = try await OpenF1.get("sessions", [("circuit_key", "=", String(circuitKey))], maxAge: 86400)
                sessionKey = sessions.filter { ($0.end ?? .distantFuture) < Date() }
                    .sorted { ($0.start ?? .distantPast) > ($1.start ?? .distantPast) }
                    .first { $0.session_name == "Race" || $0.session_name == "Qualifying" }?.session_key
                    ?? sessions.last?.session_key
            }
            guard let sk = sessionKey else { return nil }
            // A clean lap: lap 3 of the race / a timed lap, from any driver with a normal lap time.
            let laps: [OpenF1.Lap] = try await OpenF1.get("laps", [("session_key", "=", String(sk)), ("lap_number", "=", "3")], maxAge: 86400)
            let candidates = laps.filter { ($0.lap_duration ?? 0) > 55 && ($0.is_pit_out_lap ?? false) == false }
                .sorted { ($0.lap_duration ?? 999) < ($1.lap_duration ?? 999) }
            guard let lap = candidates.first, let start = OpenF1.date(lap.date_start), let dur = lap.lap_duration else { return nil }
            let pts = try await OpenF1.location(session: sk, from: start, to: start.addingTimeInterval(dur), driver: lap.driver_number)
            let clean = pts.filter { !($0.x == 0 && $0.y == 0) }
            guard clean.count > 40 else { return nil }
            return CircuitShape(xs: clean.map(\.x), ys: clean.map(\.y), rotation: 0, corners: [])
        } catch {
            return nil
        }
    }
}
