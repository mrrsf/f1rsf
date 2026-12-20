import SwiftUI

/// Every driver's tyre stints in running order, like a broadcast strategy graphic.
struct StrategyChart: View {
    var state: SessionState

    var body: some View {
        let rows = state.rows.filter { !$0.stints.isEmpty }
        let scale = Double(max(state.totalLaps ?? 0, rows.map { $0.stints.reduce(0) { $0 + max(1, $1.laps) } }.max() ?? 1, 1))
        VStack(alignment: .leading, spacing: 5) {
            if rows.isEmpty {
                Text("No tyre data yet").font(.callout).foregroundStyle(Theme.secondaryText).frame(maxWidth: .infinity).padding()
            }
            ForEach(rows) { r in
                HStack(spacing: 8) {
                    Text("\(r.position)").font(.caption.monospacedDigit().bold()).frame(width: 20, alignment: .trailing)
                    Text(state.drivers[r.number]?.tla ?? r.number).font(.caption.bold()).frame(width: 38, alignment: .leading)
                    GeometryReader { geo in
                        HStack(spacing: 2) {
                            ForEach(Array(r.stints.enumerated()), id: \.offset) { _, st in
                                let w = max(14, geo.size.width * Double(max(1, st.laps)) / scale)
                                ZStack {
                                    RoundedRectangle(cornerRadius: 4).fill(Theme.compound(st.compound).opacity(st.isNew ? 0.9 : 0.55))
                                    Text("\(st.compound.letter)\(st.laps > 3 ? " \(st.laps)" : "")")
                                        .font(.system(size: 9, weight: .heavy)).foregroundStyle(.black)
                                }
                                .frame(width: w)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                    .frame(height: 16)
                    Text("\(r.pitStops)").font(.caption2.monospacedDigit()).foregroundStyle(Theme.secondaryText).frame(width: 14)
                }
            }
            if !rows.isEmpty {
                Text("Bars show each set's laps (faded = used set). Right column: pit stops.")
                    .font(.caption2).foregroundStyle(Theme.secondaryText).padding(.top, 4)
            }
        }
    }
}
