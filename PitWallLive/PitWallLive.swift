import ActivityKit
import SwiftUI
import WidgetKit

@main struct PitWallLiveBundle: WidgetBundle {
    var body: some Widget { RaceLiveWidget() }
}

private extension Color {
    init(code: String) {
        let value = UInt64(code.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0xFFFFFF
        self.init(red: Double(value >> 16 & 255) / 255, green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255)
    }
}

private extension RaceActivity.ContentState {
    var lapText: String {
        if preRace { return "Pre-race" }
        guard let lap else { return "–" }
        return total.map { "Lap \(lap)/\($0)" } ?? "Lap \(lap)"
    }
    var shortLap: String { preRace ? "Grid" : lap.map { "L\($0)" } ?? "–" }
}

struct RaceLiveWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RaceActivity.self) { context in
            let state = context.state
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(context.attributes.title).font(.headline)
                    Text(context.attributes.session).font(.subheadline).foregroundStyle(.secondary)
                    Spacer()
                    if let flag = state.flag { FlagChip(text: flag, color: state.flagColor) }
                    Text(state.lapText).font(.headline.monospacedDigit())
                }.lineLimit(1)
                HStack(spacing: 10) { ForEach(state.top, id: \.code) { CarView(car: $0) } }
                if !state.focus.isEmpty {
                    Divider()
                    HStack(spacing: 10) { ForEach(state.focus, id: \.code) { CarView(car: $0) } }
                }
            }
            .padding(14)
            .opacity(context.isStale ? 0.5 : 1)
            .activityBackgroundTint(.black.opacity(0.75))
            .activitySystemActionForegroundColor(.white)
            .foregroundStyle(.white)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Text(state.lapText).font(.headline.monospacedDigit()).lineLimit(1).padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if let flag = state.flag { FlagChip(text: flag, color: state.flagColor) }
                    else { Text(context.attributes.title).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        HStack(spacing: 8) { ForEach(state.top, id: \.code) { CarView(car: $0) } }
                        if !state.focus.isEmpty { HStack(spacing: 8) { ForEach(state.focus, id: \.code) { CarView(car: $0) } } }
                    }
                }
            } compactLeading: {
                Text(state.shortLap).font(.caption.bold().monospacedDigit())
                    .foregroundStyle(state.flag == nil ? .white : Color(code: state.flagColor))
            } compactTrailing: {
                if let car = state.focus.first ?? state.top.first {
                    HStack(spacing: 3) {
                        Circle().fill(Color(code: car.color)).frame(width: 7, height: 7)
                        Text(car.code).font(.caption.bold())
                    }
                }
            } minimal: {
                Text(state.shortLap).font(.caption2.bold().monospacedDigit())
            }
            .keylineTint(state.flag == nil ? .red : Color(code: state.flagColor))
        }
    }
}

private struct CarView: View {
    let car: RaceActivity.Car
    var body: some View {
        HStack(spacing: 6) {
            Text("\(car.position)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            Capsule().fill(Color(code: car.color)).frame(width: 3, height: 22)
            VStack(alignment: .leading, spacing: 0) {
                Text(car.code).font(.subheadline.bold())
                Text(car.note).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            }
        }.lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct FlagChip: View {
    let text: String
    let color: String
    var body: some View {
        Text(text).font(.caption.bold()).lineLimit(1).foregroundStyle(.black)
            .padding(.horizontal, 8).padding(.vertical, 3).background(Color(code: color), in: Capsule())
    }
}
