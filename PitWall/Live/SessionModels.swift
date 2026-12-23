import Foundation
import CoreGraphics

// Shared display models for a session, filled either by the live feed or by a replay.

struct DriverInfo: Hashable, Identifiable {
    var number: String
    var tla: String
    var fullName: String
    var teamName: String
    var teamColorHex: String
    var headshotURL: URL?
    var id: String { number }
}

enum TyreCompound: String, Hashable {
    case soft = "SOFT", medium = "MEDIUM", hard = "HARD", inter = "INTERMEDIATE", wet = "WET", unknown = "UNKNOWN"
    init(_ raw: String?) { self = TyreCompound(rawValue: (raw ?? "").uppercased()) ?? .unknown }
    var letter: String {
        switch self { case .soft: "S"; case .medium: "M"; case .hard: "H"; case .inter: "I"; case .wet: "W"; case .unknown: "?" }
    }
}

enum SegmentState: Hashable { case none, yellow, green, purple, pit }

struct SectorInfo: Hashable {
    var time: String = ""
    var personalBest = false
    var overallBest = false
    var segments: [SegmentState] = []
}

struct StintInfo: Hashable {
    var compound: TyreCompound
    var laps: Int
    var isNew: Bool
}

struct TimingRow: Hashable, Identifiable {
    var number: String
    var position: Int = 99
    var gapToLeader: String = ""
    var interval: String = ""
    var lastLap: String = ""
    var lastLapPersonalBest = false
    var lastLapOverallBest = false
    var bestLap: String = ""
    var bestLapOverall = false
    var laps: Int = 0
    var inPit = false
    var pitOut = false
    var retired = false
    var stopped = false
    var knockedOut = false
    var pitStops: Int = 0
    var sectors: [SectorInfo] = []
    var stints: [StintInfo] = []
    var speedTrap: String = ""
    var gridPosition: Int?
    var id: String { number }
    var currentTyre: StintInfo? { stints.last }
    var isOut: Bool { retired || stopped }
}

enum TrackFlag: String, Hashable {
    case green, yellow, doubleYellow, safetyCar, vsc, vscEnding, red, chequered, unknown

    /// From the live feed's TrackStatus codes.
    init(code: String?) {
        switch code {
        case "1": self = .green
        case "2": self = .yellow
        case "4": self = .safetyCar
        case "5": self = .red
        case "6": self = .vsc
        case "7": self = .vscEnding
        default: self = .unknown
        }
    }

    var label: String {
        switch self {
        case .green: "Green flag"
        case .yellow: "Yellow flag"
        case .doubleYellow: "Double yellow"
        case .safetyCar: "Safety car"
        case .vsc: "Virtual safety car"
        case .vscEnding: "VSC ending"
        case .red: "Red flag"
        case .chequered: "Chequered flag"
        case .unknown: "—"
        }
    }
    var isNeutralised: Bool { self == .safetyCar || self == .vsc || self == .vscEnding || self == .red }
}

struct RaceControlMessage: Hashable, Identifiable {
    var id: String
    var date: Date
    var lap: Int?
    var category: String
    var flag: String?
    var message: String
    var driverNumber: String?
}

struct RadioClip: Hashable, Identifiable {
    var id: String
    var date: Date
    var driverNumber: String
    var url: URL
}

struct WeatherInfo: Hashable {
    var airTemp: Double?
    var trackTemp: Double?
    var humidity: Double?
    var pressure: Double?
    var rainfall: Bool = false
    var windSpeed: Double?
    var windDirection: Double?
}

struct CarTelemetry: Hashable {
    var speed: Double = 0
    var rpm: Double = 0
    var gear: Int = 0
    var throttle: Double = 0
    var brake: Double = 0
    /// Slowing force in g while braking. F1 only publishes the pedal as on or off.
    var brakeForce: Double?
    var drsOpen = false
}

// MARK: Track geometry

struct CircuitShape: Codable, Hashable {
    struct Corner: Codable, Hashable { var number: Int; var x: Double; var y: Double }
    var xs: [Double]
    var ys: [Double]
    var rotation: Double
    var corners: [Corner]

    var points: [CGPoint] { zip(xs, ys).map { CGPoint(x: $0, y: $1) } }

    /// Cumulative distance along the outline, used to place cars by lap fraction.
    func cumulative() -> [Double] {
        var c = [0.0]
        let p = points
        guard p.count > 1 else { return c }
        for i in 1..<p.count { c.append(c[i - 1] + hypot(p[i].x - p[i - 1].x, p[i].y - p[i - 1].y)) }
        return c
    }
}

/// Precomputed helper that maps a lap fraction (0 = finish line) to a point on the track.
struct TrackPath {
    let points: [CGPoint]
    let cumulative: [Double]
    var length: Double { cumulative.last ?? 0 }

    init(_ shape: CircuitShape) {
        points = shape.points
        cumulative = shape.cumulative()
    }

    func point(atFraction f: Double) -> CGPoint? {
        guard points.count > 1, length > 0 else { return points.first }
        var frac = f.truncatingRemainder(dividingBy: 1)
        if frac < 0 { frac += 1 }
        let target = frac * length
        var lo = 0, hi = cumulative.count - 1
        while lo < hi - 1 {
            let mid = (lo + hi) / 2
            if cumulative[mid] <= target { lo = mid } else { hi = mid }
        }
        let seg = cumulative[hi] - cumulative[lo]
        let t = seg > 0 ? (target - cumulative[lo]) / seg : 0
        let a = points[lo], b = points[hi]
        return CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
    }
}

/// Supplies car positions for the map at render time, without going through SwiftUI's
/// observation (so the map can animate at the display's frame rate cheaply).
protocol PositionProvider: AnyObject {
    /// The time the map should currently show.
    func renderDate() -> Date
    /// Positions in circuit coordinates keyed by driver number.
    func positions(at date: Date) -> [String: CGPoint]
    /// Whether positions are exact (car GPS) rather than estimated from timing.
    var isExact: Bool { get }
}

enum Format {
    static func lapTime(_ seconds: Double?) -> String {
        guard let s = seconds, s > 0 else { return "" }
        let m = Int(s) / 60
        let rest = s - Double(m * 60)
        return m > 0 ? String(format: "%d:%06.3f", m, rest) : String(format: "%.3f", rest)
    }

    static func gap(_ seconds: Double?) -> String {
        guard let s = seconds else { return "" }
        return String(format: "+%.3f", s)
    }

    /// Parses "1:23.456" or "23.456" into seconds.
    static func seconds(_ text: String) -> Double? {
        let t = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "+", with: "")
        guard !t.isEmpty else { return nil }
        let parts = t.split(separator: ":")
        if parts.count == 2, let m = Double(parts[0]), let s = Double(parts[1]) { return m * 60 + s }
        if parts.count == 3, let h = Double(parts[0]), let m = Double(parts[1]), let s = Double(parts[2]) { return h * 3600 + m * 60 + s }
        return Double(t)
    }
}
