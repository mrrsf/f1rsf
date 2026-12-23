import SwiftUI

/// A selected driver always overrides the short-lived broadcast cue.
struct DriverReadout: View {
    @Environment(AppSettings.self) private var settings
    let state: SessionState
    let number: String
    let source: String
    let close: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            VStack(spacing: 2) {
                Text(state.drivers[number]?.tla ?? number).font(.headline.bold())
                Text(source).font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
            }
            if let t = state.telemetry[number] {
                VStack(alignment: .leading, spacing: 1) {
                    Text(t.speed >= 0 ? String(Int(settings.speed(t.speed).rounded())) : "–").font(.title3.bold())
                    Text(settings.speedUnit).font(.caption2).foregroundStyle(.secondary)
                }
                VStack(spacing: 3) {
                    Text("GEAR").font(.caption2).foregroundStyle(.secondary)
                    Text(t.gear < 0 ? "–" : t.gear == 0 ? "N" : String(t.gear)).bold()
                }
                VStack(spacing: 4) {
                    gauge("Throttle", value: t.throttle, binary: false)
                    if t.brake > 0, let force = t.brakeForce {
                        HStack(spacing: 4) {
                            Text("Brake").frame(width: 47, alignment: .leading)
                            ProgressView(value: min(1, force / 5)).tint(Theme.accent)
                            Text(String(format: "%.1fg", force)).frame(width: 36, alignment: .trailing)
                        }.font(.caption2.bold()).accessibilityElement(children: .ignore)
                            .accessibilityLabel(String(format: "Braking at %.1f g", force))
                    } else { gauge("Brake", value: t.brake, binary: true) }
                }
            } else {
                Text("Waiting for car data").font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button(action: close) { Image(systemName: "xmark.circle.fill").frame(width: 28, height: 36) }
                .accessibilityLabel("Clear driver")
        }
        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        .padding(.horizontal, 10).padding(.vertical, 5).background(Theme.card)
        .accessibilityIdentifier("watch.telemetry")
    }

    private func gauge(_ name: String, value: Double, binary: Bool) -> some View {
        let valid = binary ? (value == 0 || value == 100) : (0...100).contains(value)
        let label = valid ? (binary ? (value > 0 ? "ON" : "OFF") : "\(Int(value))%") : "–"
        return HStack(spacing: 4) {
            Text(name).frame(width: 47, alignment: .leading)
            ProgressView(value: valid ? value / 100 : 0).tint(binary ? Theme.accent : Theme.green)
            Text(label).frame(width: 36, alignment: .trailing)
        }.font(.caption2.bold()).accessibilityElement(children: .ignore).accessibilityLabel("\(name) \(label)")
    }
}
