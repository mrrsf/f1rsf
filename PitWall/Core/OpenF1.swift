import Foundation

/// OpenF1 (https://openf1.org): free historical data from 2023 onward, used for replays,
/// telemetry and lap comparisons. Real-time OpenF1 access is paid, so live sessions use the
/// official live timing feed instead (see LiveTimingClient).
enum OpenF1 {
    static let base = "https://api.openf1.org/v1"

    struct Meeting: Codable, Hashable, Identifiable {
        var meeting_key: Int
        var meeting_name: String
        var meeting_official_name: String?
        var location: String?
        var country_name: String?
        var country_code: String?
        var circuit_key: Int?
        var circuit_short_name: String?
        var date_start: String?
        var year: Int
        var id: Int { meeting_key }
        var start: Date? { OpenF1.date(date_start) }
    }

    struct Session: Codable, Hashable, Identifiable {
        var session_key: Int
        var meeting_key: Int
        var session_name: String
        var session_type: String?
        var date_start: String?
        var date_end: String?
        var location: String?
        var country_name: String?
        var circuit_key: Int?
        var circuit_short_name: String?
        var year: Int
        var id: Int { session_key }
        var start: Date? { OpenF1.date(date_start) }
        var end: Date? { OpenF1.date(date_end) }
        var isRace: Bool { session_name == "Race" || session_name == "Sprint" }
    }

    struct Driver: Codable, Hashable, Identifiable {
        var driver_number: Int
        var broadcast_name: String?
        var full_name: String?
        var first_name: String?
        var last_name: String?
        var name_acronym: String?
        var team_name: String?
        var team_colour: String?
        var headshot_url: String?
        var session_key: Int?
        var id: Int { driver_number }
    }

    struct Location: Codable, Hashable { var date: String; var driver_number: Int; var x: Double; var y: Double }
    struct CarData: Codable, Hashable {
        var date: String
        var driver_number: Int
        var speed: Double?
        var throttle: Double?
        var brake: Double?
        var n_gear: Int?
        var rpm: Double?
        var drs: Int?
    }
    struct Position: Codable, Hashable { var date: String; var driver_number: Int; var position: Int }
    struct Interval: Codable, Hashable {
        var date: String
        var driver_number: Int
        var gap_to_leader: JSONNumberOrString?
        var interval: JSONNumberOrString?
    }
    struct Lap: Codable, Hashable {
        var driver_number: Int
        var lap_number: Int
        var date_start: String?
        var lap_duration: Double?
        var duration_sector_1: Double?
        var duration_sector_2: Double?
        var duration_sector_3: Double?
        var is_pit_out_lap: Bool?
        var st_speed: Double?
        var i1_speed: Double?
        var i2_speed: Double?
    }
    struct Stint: Codable, Hashable {
        var driver_number: Int
        var stint_number: Int
        var compound: String?
        var lap_start: Int?
        var lap_end: Int?
        var tyre_age_at_start: Int?
    }
    struct Pit: Codable, Hashable { var date: String; var driver_number: Int; var lap_number: Int?; var lane_duration: Double?; var stop_duration: Double?; var pit_duration: Double? }
    struct RaceControl: Codable, Hashable {
        var date: String
        var category: String?
        var flag: String?
        var message: String
        var lap_number: Int?
        var driver_number: Int?
        var scope: String?
        var sector: Int?
    }
    struct TeamRadio: Codable, Hashable { var date: String; var driver_number: Int; var recording_url: String }
    struct Weather: Codable, Hashable {
        var date: String
        var air_temperature: Double?
        var track_temperature: Double?
        var humidity: Double?
        var pressure: Double?
        var rainfall: Double?
        var wind_speed: Double?
        var wind_direction: Double?
    }
    struct SessionResult: Codable, Hashable {
        var driver_number: Int
        var position: Int?
        var number_of_laps: Int?
        var dnf: Bool?
        var dns: Bool?
        var dsq: Bool?
    }

    /// OpenF1 sends gaps as numbers, or as strings like "+1 LAP".
    enum JSONNumberOrString: Codable, Hashable {
        case number(Double), string(String)
        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let d = try? c.decode(Double.self) { self = .number(d) } else { self = .string(try c.decode(String.self)) }
        }
        func encode(to encoder: Encoder) throws {
            var c = encoder.singleValueContainer()
            switch self { case .number(let d): try c.encode(d); case .string(let s): try c.encode(s) }
        }
        var display: String {
            switch self {
            case .number(let d): return d == 0 ? "" : String(format: "+%.3f", d)
            case .string(let s): return s
            }
        }
    }

    // MARK: Requests

    static func get<T: Decodable>(_ endpoint: String, _ query: [(String, String, String)], maxAge: TimeInterval = 3600) async throws -> [T] {
        let url = URL.api("\(base)/\(endpoint)", query)
        do {
            return try await HTTP.shared.decode([T].self, from: url, maxAge: maxAge)
        } catch HTTPError.badStatus(404) {
            return [] // OpenF1 answers 404 when a filter matches nothing
        }
    }

    static func meetings(year: Int) async throws -> [Meeting] {
        try await get("meetings", [("year", "=", String(year))], maxAge: 3600)
    }

    static func sessions(year: Int) async throws -> [Session] {
        try await get("sessions", [("year", "=", String(year))], maxAge: 3600)
    }

    static func sessions(meetingKey: Int) async throws -> [Session] {
        try await get("sessions", [("meeting_key", "=", String(meetingKey))])
    }

    static func drivers(session: Int) async throws -> [Driver] {
        try await get("drivers", [("session_key", "=", String(session))], maxAge: 86400)
    }

    static func latestDrivers() async throws -> [Driver] {
        try await get("drivers", [("session_key", "=", "latest")], maxAge: 3600)
    }

    static func sessionWide<T: Decodable>(_ endpoint: String, session: Int) async throws -> [T] {
        try await get(endpoint, [("session_key", "=", String(session))], maxAge: 86400)
    }

    static func location(session: Int, from: Date, to: Date, driver: Int? = nil) async throws -> [Location] {
        var q: [(String, String, String)] = [("session_key", "=", String(session)), ("date", ">=", iso(from)), ("date", "<", iso(to))]
        if let driver { q.append(("driver_number", "=", String(driver))) }
        return try await get("location", q, maxAge: 86400)
    }

    static func carData(session: Int, driver: Int, from: Date, to: Date) async throws -> [CarData] {
        try await get("car_data", [("session_key", "=", String(session)), ("driver_number", "=", String(driver)),
                                   ("date", ">=", iso(from)), ("date", "<", iso(to))], maxAge: 86400)
    }

    static func laps(session: Int, driver: Int? = nil) async throws -> [Lap] {
        var q: [(String, String, String)] = [("session_key", "=", String(session))]
        if let driver { q.append(("driver_number", "=", String(driver))) }
        return try await get("laps", q, maxAge: 86400)
    }

    // MARK: Dates

    private static let fmtFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()
    private static let fmtPlain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; return f
    }()

    static func date(_ s: String?) -> Date? {
        guard var s else { return nil }
        // OpenF1 uses microseconds (6 digits); ISO8601DateFormatter wants up to 3.
        if let dot = s.firstIndex(of: "."), let end = s[dot...].firstIndex(where: { $0 == "+" || $0 == "Z" || $0 == "-" }) {
            let frac = s[s.index(after: dot)..<end]
            if frac.count > 3 { s.replaceSubrange(s.index(after: dot)..<end, with: frac.prefix(3)) }
        }
        return fmtFrac.date(from: s) ?? fmtPlain.date(from: s)
    }

    static func iso(_ d: Date) -> String { fmtFrac.string(from: d) }
}
