import Foundation
import Observation

/// Everything the session screens show. Filled by `LiveTimingStore` (live) or `ReplayEngine`.
@MainActor
@Observable
final class SessionState {
    var title = ""
    var subtitle = ""
    var sessionName = ""
    var sessionStatus = ""
    var statusText = ""
    var isRace = true
    var isConnected = false
    var isLoading = false
    var errorText: String?

    var drivers: [String: DriverInfo] = [:]
    var rows: [TimingRow] = []
    var flag: TrackFlag = .unknown
    var currentLap: Int?
    var totalLaps: Int?
    /// Session clock: seconds remaining at `clockAt`, counting down if `clockRunning`.
    var clockRemaining: Double?
    var clockAt = Date()
    var clockRunning = false

    var raceControl: [RaceControlMessage] = []
    var radios: [RadioClip] = []
    var weather: WeatherInfo?
    var circuit: CircuitShape?
    var telemetry: [String: CarTelemetry] = [:]
    var hasTelemetry = false
    var positionsAreExact = false

    @ObservationIgnored var positionProvider: PositionProvider?
    /// Bumped when the provider changes so the map re-reads it.
    var providerVersion = 0

    func driver(_ number: String) -> DriverInfo? { drivers[number] }

    func row(_ number: String) -> TimingRow? { rows.first { $0.number == number } }

    var leaderLapSeconds: Double? {
        rows.lazy.compactMap { Format.seconds($0.lastLap) }.first
    }

    func remaining(at date: Date) -> Double? {
        guard let r = clockRemaining else { return nil }
        return clockRunning ? max(0, r - date.timeIntervalSince(clockAt)) : r
    }

    func reset() {
        title = ""; subtitle = ""; sessionName = ""; sessionStatus = ""
        drivers = [:]; rows = []; flag = .unknown; currentLap = nil; totalLaps = nil
        clockRemaining = nil; raceControl = []; radios = []; weather = nil; telemetry = [:]
        hasTelemetry = false; positionsAreExact = false; errorText = nil
    }
}
