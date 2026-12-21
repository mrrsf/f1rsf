import SwiftUI

/// A selected driver always overrides the short-lived broadcast cue.
struct DriverReadout: View {
    let state: SessionState
    let number: String
    let automatic: Bool
    let close: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            VStack(spacing: 2) {
                Text(state.drivers[number]?.tla ?? number).font(.headline.bold())
                Text(automatic ? "ON TV" : "PINNED").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
            }
            if let t = state.telemetry[number] {
                VStack(alignment: .leading, spacing: 1) {
                    Text(t.speed >= 0 ? String(Int(t.speed.rounded())) : "–").font(.title3.bold())
                    Text("km/h").font(.caption2).foregroundStyle(.secondary)
                }
                VStack(spacing: 3) {
                    Text("GEAR").font(.caption2).foregroundStyle(.secondary)
                    Text(t.gear < 0 ? "–" : t.gear == 0 ? "N" : String(t.gear)).bold()
                }
                VStack(spacing: 4) {
                    gauge("Throttle", value: t.throttle, binary: false)
                    gauge("Brake", value: t.brake, binary: true)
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
