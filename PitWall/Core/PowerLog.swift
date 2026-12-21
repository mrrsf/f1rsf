import SwiftUI
import UIKit

/// Battery and heat while watching. Only counts time when video is running and the phone isn't charging.
struct PowerSession: Codable, Identifiable {
    var id = UUID()
    var start = Date()
    var title: String
    var minutes = 0.0
    var mapMinutes = 0.0
    var autoMinutes = 0.0
    var innerMinutes = 0.0
    var lowPowerMinutes = 0.0
    var used = 0.0
    var hottest = 0
    var scans = 0
    var scanSeconds = 0.0

    var heat: String { ["Normal", "Warm", "Hot", "Critical"][min(3, max(0, hottest))] }
    /// iOS may report the level in coarse steps, so short sessions give no useful rate.
    var perTwoHours: Int? { minutes >= 45 && used > 0 ? Int((used / minutes * 12000).rounded()) : nil }
    var summary: String {
        String(format: "%.0f min, battery %.0f%%, heat %@, map %.0f min, Auto %.0f min, inner screen %.0f min, Low Power %.0f min, %d scans averaging %.0f ms",
               minutes, used * 100, heat, mapMinutes, autoMinutes, innerMinutes, lowPowerMinutes,
               scans, scans > 0 ? scanSeconds / Double(scans) * 1000 : 0)
    }
}

@MainActor final class PowerLog: ObservableObject {
    static let shared = PowerLog()
    @Published private(set) var sessions: [PowerSession] = []
    private let key = "pitwall.power.sessions"
    private var scans = 0
    private var scanSeconds = 0.0

    private init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode([PowerSession].self, from: data) { sessions = saved }
    }

    func scanned(seconds: Double) { scans += 1; scanSeconds += seconds }
    func clear() { sessions = []; UserDefaults.standard.removeObject(forKey: key) }

    /// Runs for as long as the player is open.
    func watch(_ title: String, clock: VideoClock) async {
        let device = UIDevice.current
        device.isBatteryMonitoringEnabled = true
        scans = 0
        scanSeconds = 0
        var session = PowerSession(title: title)
        var last: (time: Date, level: Double)?
        while !Task.isCancelled {
            let level = Double(device.batteryLevel)
            if level >= 0, device.batteryState == .unplugged, clock.tick.running {
                let now = Date()
                if let last, now.timeIntervalSince(last.time) < 90 {
                    let step = now.timeIntervalSince(last.time) / 60
                    let defaults = UserDefaults.standard
                    let map = (defaults.object(forKey: "pitwall.player.showMap") as? Bool ?? true) && !clock.mapHidden
                    session.minutes += step
                    session.used += max(0, last.level - level)
                    if map { session.mapMinutes += step }
                    if map && defaults.bool(forKey: "pitwall.watch.captionAssist") { session.autoMinutes += step }
                    if ProcessInfo.processInfo.isLowPowerModeEnabled { session.lowPowerMinutes += step }
                    if Self.innerScreen { session.innerMinutes += step }
                    session.hottest = max(session.hottest, ProcessInfo.processInfo.thermalState.rawValue)
                    session.scans = scans
                    session.scanSeconds = scanSeconds
                    if session.minutes >= 5 { save(session) }
                }
                last = (now, level)
            } else { last = nil }
            do { try await Task.sleep(for: .seconds(30)) } catch { break }
        }
        if session.minutes >= 5 { AppLog.add("power", session.title + ": " + session.summary) }
    }

    private static var innerScreen: Bool {
        let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene
        guard let size = scene?.windows.first?.bounds.size else { return false }
        return min(size.width, size.height) > 500
    }

    private func save(_ session: PowerSession) {
        if let i = sessions.firstIndex(where: { $0.id == session.id }) { sessions[i] = session }
        else { sessions.insert(session, at: 0) }
        sessions = Array(sessions.prefix(30))
        if let data = try? JSONEncoder().encode(sessions) { UserDefaults.standard.set(data, forKey: key) }
    }
}

struct PowerView: View {
    @ObservedObject private var log = PowerLog.shared
    var body: some View {
        List {
            if log.sessions.isEmpty {
                Text("Watch at least 5 minutes of video off the charger and it will show here.")
                    .foregroundStyle(Theme.secondaryText)
            }
            ForEach(log.sessions) { s in
                Section {
                    LabeledContent("Battery used", value: String(format: "%.0f%% in %.0f min", s.used * 100, s.minutes))
                    LabeledContent("Rate for 2 hours", value: s.perTwoHours.map { "About \($0)%" } ?? "Needs a longer session")
                    LabeledContent("Hottest", value: s.heat)
                    LabeledContent("Map on", value: String(format: "%.0f min", s.mapMinutes))
                    LabeledContent("Auto on", value: String(format: "%.0f min", s.autoMinutes))
                    LabeledContent("Inner screen", value: String(format: "%.0f min", s.innerMinutes))
                    if s.lowPowerMinutes > 0 { LabeledContent("Low Power Mode", value: String(format: "%.0f min", s.lowPowerMinutes)) }
                    if s.scans > 0 {
                        LabeledContent("Caption scans", value: String(format: "%d, %.0f ms each", s.scans, s.scanSeconds / Double(s.scans) * 1000))
                    }
                } header: { Text(s.title) } footer: { Text(s.start.formatted(date: .abbreviated, time: .shortened)) }
            }
        }
        .navigationTitle("Battery & heat")
        .toolbar {
            if !log.sessions.isEmpty {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    ShareLink(item: log.sessions.map { "\($0.start.formatted()) \($0.title): \($0.summary)" }.joined(separator: "\n"))
                    Button("Clear", role: .destructive) { log.clear() }
                }
            }
        }
    }
}
