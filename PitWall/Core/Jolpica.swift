import Foundation

/// Jolpica (the free, community-run successor of the Ergast API): schedule, results, standings.
/// https://github.com/jolpica/jolpica-f1
enum Jolpica {
    static let base = "https://api.jolpi.ca/ergast/f1"

    // MARK: Models

    struct Location: Codable, Hashable { var lat: String?; var long: String?; var locality: String?; var country: String? }
    struct Circuit: Codable, Hashable {
        var circuitId: String
        var url: String?
        var circuitName: String
        var Location: Location?
    }
    struct DateTimePair: Codable, Hashable { var date: String; var time: String? }

    struct Driver: Codable, Hashable, Identifiable {
        var driverId: String
        var permanentNumber: String?
        var code: String?
        var url: String?
        var givenName: String
        var familyName: String
        var dateOfBirth: String?
        var nationality: String?
        var id: String { driverId }
        var fullName: String { "\(givenName) \(familyName)" }
        var tla: String { code ?? String(familyName.prefix(3)).uppercased() }
    }

    struct Constructor: Codable, Hashable, Identifiable {
        var constructorId: String
        var url: String?
        var name: String
        var nationality: String?
        var id: String { constructorId }
    }

    struct TimeValue: Codable, Hashable { var millis: String?; var time: String? }
    struct FastestLap: Codable, Hashable {
        var rank: String?
        var lap: String?
        var Time: TimeValue?
    }

    struct Result: Codable, Hashable, Identifiable {
        var number: String?
        var position: String?
        var positionText: String?
        var points: String?
        var Driver: Driver
        var Constructor: Constructor?
        var grid: String?
        var laps: String?
        var status: String?
        var Time: TimeValue?
        var FastestLap: FastestLap?
        var id: String { Driver.driverId }
        var pointsValue: Double { Double(points ?? "0") ?? 0 }
        var positionValue: Int { Int(position ?? "") ?? 99 }
        /// Finishing time, gap, or retirement reason.
        var displayTime: String { Time?.time ?? status ?? "" }
        var positionsGained: Int? {
            guard let g = Int(grid ?? ""), g > 0, let p = Int(position ?? "") else { return nil }
            return g - p
        }
    }

    struct QualifyingResult: Codable, Hashable, Identifiable {
        var number: String?
        var position: String?
        var Driver: Driver
        var Constructor: Constructor?
        var Q1: String?
        var Q2: String?
        var Q3: String?
        var id: String { Driver.driverId }
        var best: String { Q3 ?? Q2 ?? Q1 ?? "" }
    }

    struct PitStop: Codable, Hashable { var driverId: String; var lap: String; var stop: String; var time: String?; var duration: String? }

    struct Race: Codable, Hashable, Identifiable {
        var season: String
        var round: String
        var url: String?
        var raceName: String
        var Circuit: Circuit
        var date: String
        var time: String?
        var FirstPractice: DateTimePair?
        var SecondPractice: DateTimePair?
        var ThirdPractice: DateTimePair?
        var Qualifying: DateTimePair?
        var Sprint: DateTimePair?
        var SprintQualifying: DateTimePair?
        var SprintShootout: DateTimePair?
        var Results: [Result]?
        var SprintResults: [Result]?
        var QualifyingResults: [QualifyingResult]?
        var PitStops: [PitStop]?

        var id: String { "\(season)-\(round)" }
        var roundNumber: Int { Int(round) ?? 0 }
        var raceDate: Date? { Jolpica.date(date, time) }
        var country: String { Circuit.Location?.country ?? "" }
        var locality: String { Circuit.Location?.locality ?? "" }
        var isSprintWeekend: Bool { Sprint != nil }
        var shortName: String { raceName.replacingOccurrences(of: " Grand Prix", with: "") }

        /// All sessions of the weekend in order, with their start times.
        var sessions: [WeekendSession] {
            var s: [WeekendSession] = []
            func add(_ kind: WeekendSession.Kind, _ p: DateTimePair?) {
                if let p, let d = Jolpica.date(p.date, p.time) { s.append(.init(kind: kind, start: d, race: self)) }
            }
            add(.fp1, FirstPractice)
            add(.fp2, SecondPractice)
            add(.fp3, ThirdPractice)
            add(.sprintQualifying, SprintQualifying ?? SprintShootout)
            add(.sprint, Sprint)
            add(.qualifying, Qualifying)
            add(.race, DateTimePair(date: date, time: time))
            return s.sorted { $0.start < $1.start }
        }
        var weekendStart: Date { sessions.first?.start ?? raceDate ?? .distantPast }
        var weekendEnd: Date { (raceDate ?? .distantPast).addingTimeInterval(2.5 * 3600) }
    }

    struct WeekendSession: Hashable, Identifiable {
        enum Kind: String, CaseIterable, Codable {
            case fp1 = "Practice 1", fp2 = "Practice 2", fp3 = "Practice 3"
            case sprintQualifying = "Sprint Qualifying", sprint = "Sprint"
            case qualifying = "Qualifying", race = "Race"
            var short: String {
                switch self {
                case .fp1: "FP1"; case .fp2: "FP2"; case .fp3: "FP3"
                case .sprintQualifying: "SQ"; case .sprint: "Sprint"
                case .qualifying: "Quali"; case .race: "Race"
                }
            }
            var isMajor: Bool { self == .race || self == .qualifying || self == .sprint || self == .sprintQualifying }
            /// Typical length, used to tell whether a session is in progress.
            var duration: TimeInterval {
                switch self {
                case .race: 2 * 3600
                case .sprint: 3600
                case .qualifying: 3600 + 600
                case .sprintQualifying: 2700
                default: 3600
                }
            }
        }
        var kind: Kind
        var start: Date
        var race: Race
        var id: String { "\(race.id)-\(kind.rawValue)" }
        var end: Date { start.addingTimeInterval(kind.duration) }
        var isLive: Bool { let n = Date(); return n >= start && n <= end }
    }

    struct DriverStanding: Codable, Hashable, Identifiable {
        var position: String?
        var positionText: String?
        var points: String
        var wins: String
        var Driver: Driver
        var Constructors: [Constructor]
        var id: String { Driver.driverId }
        var pointsValue: Double { Double(points) ?? 0 }
        var team: Constructor? { Constructors.last }
    }

    struct ConstructorStanding: Codable, Hashable, Identifiable {
        var position: String?
        var positionText: String?
        var points: String
        var wins: String
        var Constructor: Constructor
        var id: String { Constructor.constructorId }
        var pointsValue: Double { Double(points) ?? 0 }
    }

    // MARK: Envelopes

    private struct Envelope<T: Decodable>: Decodable { var MRData: T }
    private struct RaceTableData: Decodable { var RaceTable: RaceTable }
    private struct RaceTable: Decodable { var Races: [Race] }
    private struct StandingsData: Decodable { var StandingsTable: StandingsTable }
    private struct StandingsTable: Decodable { var StandingsLists: [StandingsList] }
    private struct StandingsList: Decodable {
        var season: String
        var round: String
        var DriverStandings: [DriverStanding]?
        var ConstructorStandings: [ConstructorStanding]?
    }
    private struct DriverTableData: Decodable { var DriverTable: DriverTable }
    private struct DriverTable: Decodable { var Drivers: [Driver] }
    private struct ConstructorTableData: Decodable { var ConstructorTable: ConstructorTable }
    private struct ConstructorTable: Decodable { var Constructors: [Constructor] }

    // MARK: Requests

    private static func races(_ path: String, maxAge: TimeInterval = 600) async throws -> [Race] {
        let url = URL.api("\(base)/\(path).json", [("limit", "=", "100")])
        return try await HTTP.shared.decode(Envelope<RaceTableData>.self, from: url, maxAge: maxAge).MRData.RaceTable.Races
    }

    /// The season calendar. `season` is a year or "current".
    static func schedule(_ season: String = "current") async throws -> [Race] {
        try await races(season, maxAge: 3600)
    }

    static func results(season: String, round: String) async throws -> Race? {
        try await races("\(season)/\(round)/results").first
    }

    static func qualifying(season: String, round: String) async throws -> Race? {
        try await races("\(season)/\(round)/qualifying").first
    }

    static func sprint(season: String, round: String) async throws -> Race? {
        try await races("\(season)/\(round)/sprint").first
    }

    static func pitStops(season: String, round: String) async throws -> [PitStop] {
        try await races("\(season)/\(round)/pitstops").first?.PitStops ?? []
    }

    /// Every race result of the season (paged, since the API caps each page).
    static func seasonResults(_ season: String = "current") async throws -> [Race] {
        var all: [Race] = []
        var offset = 0
        while offset < 2000 {
            let url = URL.api("\(base)/\(season)/results.json", [("limit", "=", "100"), ("offset", "=", String(offset))])
            struct Paged: Decodable { var total: String; var RaceTable: RaceTable }
            let page = try await HTTP.shared.decode(Envelope<Paged>.self, from: url, maxAge: 900).MRData
            // Pages can split one race's results; merge by round.
            for r in page.RaceTable.Races {
                if let i = all.firstIndex(where: { $0.round == r.round }) {
                    all[i].Results = (all[i].Results ?? []) + (r.Results ?? [])
                } else { all.append(r) }
            }
            offset += 100
            if offset >= Int(page.total) ?? 0 { break }
        }
        return all
    }

    static func driverResults(season: String, driverId: String) async throws -> [Race] {
        try await races("\(season)/drivers/\(driverId)/results", maxAge: 900)
    }

    static func constructorResults(season: String, constructorId: String) async throws -> [Race] {
        try await races("\(season)/constructors/\(constructorId)/results", maxAge: 900)
    }

    static func driverStandings(_ season: String = "current", round: String? = nil) async throws -> [DriverStanding] {
        let path = round.map { "\(season)/\($0)" } ?? season
        let url = URL.api("\(base)/\(path)/driverStandings.json", [("limit", "=", "100")])
        return try await HTTP.shared.decode(Envelope<StandingsData>.self, from: url, maxAge: 600)
            .MRData.StandingsTable.StandingsLists.first?.DriverStandings ?? []
    }

    static func constructorStandings(_ season: String = "current") async throws -> [ConstructorStanding] {
        let url = URL.api("\(base)/\(season)/constructorStandings.json", [("limit", "=", "100")])
        return try await HTTP.shared.decode(Envelope<StandingsData>.self, from: url, maxAge: 600)
            .MRData.StandingsTable.StandingsLists.first?.ConstructorStandings ?? []
    }

    static func drivers(_ season: String = "current") async throws -> [Driver] {
        let url = URL.api("\(base)/\(season)/drivers.json", [("limit", "=", "100")])
        return try await HTTP.shared.decode(Envelope<DriverTableData>.self, from: url, maxAge: 3600).MRData.DriverTable.Drivers
    }

    static func constructors(_ season: String = "current") async throws -> [Constructor] {
        let url = URL.api("\(base)/\(season)/constructors.json", [("limit", "=", "100")])
        return try await HTTP.shared.decode(Envelope<ConstructorTableData>.self, from: url, maxAge: 3600).MRData.ConstructorTable.Constructors
    }

    /// Career wins/podiums/poles for a driver: counts across all seasons.
    static func careerCount(driverId: String, kind: String) async throws -> Int {
        // kind: "results/1" (wins), "qualifying/1" (poles)
        let url = URL.api("\(base)/drivers/\(driverId)/\(kind).json", [("limit", "=", "1")])
        struct Total: Decodable { var total: String }
        return Int(try await HTTP.shared.decode(Envelope<Total>.self, from: url, maxAge: 86400).MRData.total) ?? 0
    }

    // MARK: Dates

    static func date(_ day: String, _ time: String?) -> Date? {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        if let time {
            let t = time.hasSuffix("Z") ? time : time + "Z"
            return iso.date(from: "\(day)T\(t)")
        }
        return iso.date(from: "\(day)T12:00:00Z")
    }
}
