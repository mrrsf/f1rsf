import SwiftUI
import AVFoundation

struct RaceControlList: View {
    var state: SessionState
    var limit: Int? = nil
    var body: some View {
        let msgs = limit.map { Array(state.raceControl.prefix($0)) } ?? state.raceControl
        if msgs.isEmpty {
            Text("No messages yet").font(.callout).foregroundStyle(Theme.secondaryText).frame(maxWidth: .infinity).padding()
        }
        ForEach(msgs) { m in
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: icon(m)).foregroundStyle(color(m)).frame(width: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(m.message).font(.callout)
                    Text([m.lap.map { "Lap \($0)" }, m.date.formatted(date: .omitted, time: .shortened)].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption2).foregroundStyle(Theme.secondaryText)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 6)
        }
    }
    private func icon(_ m: RaceControlMessage) -> String {
        switch m.flag {
        case "CHEQUERED": "flag.checkered"
        case .some: "flag.fill"
        default: m.category == "SafetyCar" ? "car.fill" : m.message.contains("PENALTY") || m.message.contains("INVESTIGATION") ? "exclamationmark.triangle.fill" : "info.circle"
        }
    }
    private func color(_ m: RaceControlMessage) -> Color {
        switch m.flag {
        case "RED": Theme.accent
        case "YELLOW", "DOUBLE YELLOW": Theme.yellow
        case "GREEN", "CLEAR": Theme.green
        case "BLUE": .blue
        case "BLACK AND WHITE": .white
        default: m.category == "SafetyCar" ? Theme.yellow : Theme.secondaryText
        }
    }
}

@MainActor
@Observable
final class RadioPlayer {
    static let shared = RadioPlayer()
    var playingId: String?
    private var player: AVPlayer?
    private var observer: Any?

    func toggle(_ clip: RadioClip) {
        if playingId == clip.id { stop(); return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        let item = AVPlayerItem(url: clip.url)
        player = AVPlayer(playerItem: item)
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.playingId = nil }
        }
        player?.play()
        playingId = clip.id
    }

    func stop() { player?.pause(); playingId = nil }
}

struct RadioList: View {
    var state: SessionState
    var limit: Int? = nil
    @State private var player = RadioPlayer.shared
    var body: some View {
        let clips = limit.map { Array(state.radios.prefix($0)) } ?? state.radios
        if clips.isEmpty {
            Text("No team radio yet").font(.callout).foregroundStyle(Theme.secondaryText).frame(maxWidth: .infinity).padding()
        }
        ForEach(clips) { c in
            let d = state.drivers[c.driverNumber]
            Button { player.toggle(c) } label: {
                HStack(spacing: 10) {
                    Image(systemName: player.playingId == c.id ? "stop.circle.fill" : "play.circle.fill")
                        .font(.title2).foregroundStyle(d?.color ?? .white)
                    TeamStripe(color: d?.color ?? .gray)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(d?.fullName ?? "Car \(c.driverNumber)").font(.callout.weight(.semibold))
                        Text(c.date.formatted(date: .omitted, time: .shortened)).font(.caption2).foregroundStyle(Theme.secondaryText)
                    }
                    Spacer()
                    Image(systemName: "waveform").foregroundStyle(player.playingId == c.id ? Theme.accent : Theme.secondaryText)
                        .symbolEffect(.variableColor.iterative, isActive: player.playingId == c.id)
                }
                .padding(.vertical, 4)
            }
            .buttonStyle(.plain)
        }
    }
}

struct WeatherStrip: View {
    var weather: WeatherInfo?
    @Environment(AppSettings.self) private var settings
    var body: some View {
        if let w = weather {
            HStack(spacing: 14) {
                item("thermometer.medium", settings.temperature(w.airTemp), "Air")
                item("road.lanes", settings.temperature(w.trackTemp), "Track")
                item("humidity.fill", w.humidity.map { "\(Int($0))%" } ?? "–", "Humidity")
                item("wind", w.windSpeed.map { String(format: "%.1f m/s", $0) } ?? "–", "Wind")
                item(w.rainfall ? "cloud.rain.fill" : "sun.max.fill", w.rainfall ? "Rain" : "Dry", "Track")
            }
            .frame(maxWidth: .infinity)
        }
    }
    private func item(_ icon: String, _ value: String, _ label: String) -> some View {
        VStack(spacing: 3) {
            Image(systemName: icon).font(.callout).foregroundStyle(Theme.secondaryText)
            Text(value).font(.caption.weight(.bold)).monospacedDigit()
            Text(label).font(.system(size: 9)).foregroundStyle(Theme.secondaryText)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Details for one driver during a session: position, gaps, tyres, and telemetry when available.
struct DriverPanel: View {
    var state: SessionState
    var number: String
    var onClose: () -> Void

    var body: some View {
        let d = state.drivers[number]
        let r = state.row(number)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                AsyncImage(url: d?.headshotURL) { img in img.resizable().scaledToFit() } placeholder: {
                    Circle().fill(d?.color.opacity(0.3) ?? .gray)
                }
                .frame(width: 52, height: 52)
                .background(d?.color.opacity(0.25) ?? .clear, in: Circle())
                .clipShape(Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(d?.fullName ?? "Car \(number)").font(.headline)
                    Text(d?.teamName ?? "").font(.caption).foregroundStyle(d?.color ?? Theme.secondaryText)
                }
                Spacer()
                if let p = r?.position, p < 99 {
                    Text("P\(p)").font(.system(size: 28, weight: .heavy, design: .rounded))
                }
                Button(action: onClose) { Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(Theme.secondaryText) }
            }
            if let r {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 8) {
                    stat("Gap", r.position == 1 ? "—" : r.gapToLeader)
                    stat("Interval", r.position == 1 ? "—" : r.interval)
                    stat("Last lap", r.lastLap)
                    stat("Best lap", r.bestLap)
                    stat("Laps", "\(r.laps)")
                    stat("Pit stops", "\(r.pitStops)")
                    stat("Speed trap", r.speedTrap.isEmpty ? "–" : (Double(r.speedTrap).map { "\(Int(AppSettings.shared.speed($0).rounded())) \(AppSettings.shared.speedUnit)" } ?? r.speedTrap))
                    stat("Grid", r.gridPosition.map { "P\($0)" } ?? "–")
                }
                if !r.stints.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("TYRES").font(.caption2.bold()).foregroundStyle(Theme.secondaryText)
                        HStack(spacing: 6) {
                            ForEach(Array(r.stints.enumerated()), id: \.offset) { _, s in
                                HStack(spacing: 4) { TyreBadge(compound: s.compound, size: 18); Text("\(s.laps)L").font(.caption2) }
                                    .padding(.horizontal, 6).padding(.vertical, 3).background(Theme.cardRaised, in: Capsule())
                            }
                        }
                    }
                }
                if !r.sectors.isEmpty {
                    HStack {
                        ForEach(Array(r.sectors.enumerated()), id: \.offset) { i, s in
                            stat("S\(i + 1)", s.time.isEmpty ? "–" : s.time, color: s.overallBest ? Theme.purple : s.personalBest ? Theme.green : .white)
                        }
                    }
                }
            }
            if let t = state.telemetry[number] {
                TelemetryGauges(t: t, color: d?.color ?? Theme.accent)
            } else if !state.hasTelemetry {
                Text(state.positionsAreExact ? "Telemetry loads in a moment…" : "Live speed, throttle and brake need an F1 TV token (Settings). They're free in replays.")
                    .font(.caption).foregroundStyle(Theme.secondaryText)
            }
        }
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke((d?.color ?? .white).opacity(0.5)))
    }

    private func stat(_ label: String, _ value: String, color: Color = .white) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label.uppercased()).font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.secondaryText)
            Text(value.isEmpty ? "–" : value).font(.system(size: 13, weight: .semibold, design: .monospaced)).foregroundStyle(color)
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct TelemetryGauges: View {
    var t: CarTelemetry
    var color: Color
    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                Circle().trim(from: 0.15, to: 0.85).stroke(.white.opacity(0.1), style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(90))
                Circle().trim(from: 0.15, to: 0.15 + 0.7 * min(1, t.speed / 360)).stroke(color, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(90))
                VStack(spacing: 0) {
                    Text("\(Int(AppSettings.shared.speed(t.speed).rounded()))").font(.system(size: 26, weight: .heavy, design: .rounded)).monospacedDigit()
                    Text(AppSettings.shared.speedUnit.uppercased()).font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.secondaryText)
                    Text(t.gear == 0 ? "N" : "\(t.gear)").font(.system(size: 14, weight: .heavy)).foregroundStyle(color)
                }
            }
            .frame(width: 104, height: 104)
            .animation(.linear(duration: 0.25), value: t.speed)
            VStack(alignment: .leading, spacing: 8) {
                bar("Throttle", t.throttle / 100, Theme.green)
                bar("Brake", t.brake > 0 ? 1 : 0, Theme.accent)
                bar("RPM", t.rpm / 13000, .white)
                HStack(spacing: 6) {
                    Text("DRS").font(.caption2.bold())
                    Text(t.drsOpen ? "OPEN" : "closed").font(.caption2.bold())
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(t.drsOpen ? Theme.green : Color.white.opacity(0.1), in: Capsule())
                        .foregroundStyle(t.drsOpen ? .black : Theme.secondaryText)
                }
            }
        }
    }
    private func bar(_ label: String, _ v: Double, _ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label.uppercased()).font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.secondaryText)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.1))
                    Capsule().fill(c).frame(width: g.size.width * max(0, min(1, v)))
                }
            }
            .frame(height: 6)
            .animation(.linear(duration: 0.2), value: v)
        }
    }
}
