import SwiftUI

enum TowerColumn: String, CaseIterable {
    case interval = "Interval", gap = "Leader", lastLap = "Last lap", bestLap = "Best lap", pits = "Pits"
}

/// The timing tower: position, driver, gaps and tyres. Tap a row for driver details.
struct TimingTowerView: View {
    var state: SessionState
    @Binding var selected: String?
    var wide: Bool
    var favoriteCode: String?
    @State private var column: TowerColumn = .interval

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(state.rows) { row in
                        TowerRow(row: row, driver: state.drivers[row.number], column: effectiveColumn, wide: wide,
                                 isRace: state.isRace, selected: selected == row.number,
                                 favorite: favoriteCode != nil && state.drivers[row.number]?.tla == favoriteCode)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                withAnimation(.snappy) { selected = selected == row.number ? nil : row.number }
                            }
                    }
                }
                .padding(.bottom, 8)
                .animation(.snappy, value: state.rows.map(\.number))
            }
            .scrollIndicators(.hidden)
        }
        .onAppear { if !state.isRace { column = .bestLap } }
        .onChange(of: state.isRace) { _, race in column = race ? .interval : .bestLap }
    }

    private var effectiveColumn: TowerColumn { column }

    private var header: some View {
        HStack {
            Text("POS").frame(width: 30)
            Text("DRIVER")
            Spacer()
            Menu {
                ForEach(TowerColumn.allCases, id: \.self) { c in Button(c.rawValue) { column = c } }
            } label: {
                HStack(spacing: 3) { Text(column.rawValue.uppercased()); Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)) }
            }
            if wide { Text("LAST").frame(width: 74, alignment: .trailing); Text("SECTORS").frame(width: 92) }
            Text("TYRE").frame(width: 44)
        }
        .font(.system(size: 10, weight: .bold)).tracking(0.8)
        .foregroundStyle(Theme.secondaryText)
        .padding(.horizontal, 10).padding(.vertical, 6)
    }
}

struct TowerRow: View {
    var row: TimingRow
    var driver: DriverInfo?
    var column: TowerColumn
    var wide: Bool
    var isRace: Bool
    var selected: Bool
    var favorite: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text(row.position < 99 ? "\(row.position)" : "–")
                .font(.system(size: 15, weight: .heavy, design: .rounded)).monospacedDigit()
                .frame(width: 26)
            TeamStripe(color: driver?.color ?? .gray)
            Text(driver?.tla ?? row.number)
                .font(.system(size: 15, weight: .heavy, design: .rounded))
                .foregroundStyle(row.isOut || row.knockedOut ? Theme.secondaryText : .white)
            if favorite { Image(systemName: "star.fill").font(.system(size: 9)).foregroundStyle(Theme.yellow) }
            statusBadge
            Spacer(minLength: 4)
            Text(value)
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .foregroundStyle(valueColor)
                .lineLimit(1).minimumScaleFactor(0.7)
            if wide {
                Text(row.lastLap)
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                    .foregroundStyle(row.lastLapOverallBest ? Theme.purple : row.lastLapPersonalBest ? Theme.green : .white)
                    .frame(width: 74, alignment: .trailing)
                MiniSectors(sectors: row.sectors).frame(width: 92)
            }
            HStack(spacing: 3) {
                if let t = row.currentTyre {
                    TyreBadge(compound: t.compound, size: 18)
                    Text("\(t.laps)").font(.system(size: 10, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.secondaryText)
                } else {
                    Spacer()
                }
            }
            .frame(width: 44, alignment: .leading)
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(selected ? (driver?.color ?? .gray).opacity(0.25) : (favorite ? Theme.cardRaised : Theme.card),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .padding(.horizontal, 6)
    }

    @ViewBuilder private var statusBadge: some View {
        if row.isOut {
            badge("OUT", .gray)
        } else if row.inPit {
            badge("PIT", Theme.accent)
        } else if row.pitOut {
            badge("OUT LAP", .orange)
        } else if row.knockedOut {
            badge("KO", .gray)
        } else if isRace, row.position > 1, let i = Format.seconds(row.interval.replacingOccurrences(of: "+", with: "")), i > 0, i < 1.0 {
            badge("<1s", Theme.green)
        }
    }

    private func badge(_ t: String, _ c: Color) -> some View {
        Text(t).font(.system(size: 9, weight: .heavy)).padding(.horizontal, 5).padding(.vertical, 2)
            .background(c.opacity(0.8), in: RoundedRectangle(cornerRadius: 4))
    }

    private var value: String {
        switch column {
        case .interval:
            if row.position == 1 { return isRace ? "Leader" : row.bestLap }
            return row.interval.isEmpty ? row.gapToLeader : row.interval
        case .gap: return row.position == 1 ? (isRace ? "Leader" : row.bestLap) : row.gapToLeader
        case .lastLap: return row.lastLap
        case .bestLap: return row.bestLap
        case .pits: return "\(row.pitStops) stop\(row.pitStops == 1 ? "" : "s")"
        }
    }

    private var valueColor: Color {
        switch column {
        case .bestLap: return row.bestLapOverall ? Theme.purple : .white
        case .lastLap: return row.lastLapOverallBest ? Theme.purple : row.lastLapPersonalBest ? Theme.green : .white
        default: return .white.opacity(0.9)
        }
    }
}

struct MiniSectors: View {
    var sectors: [SectorInfo]
    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(sectors.enumerated()), id: \.offset) { _, s in
                HStack(spacing: 1) {
                    if s.segments.isEmpty {
                        RoundedRectangle(cornerRadius: 1).fill(color(s)).frame(height: 4)
                    } else {
                        ForEach(Array(s.segments.enumerated()), id: \.offset) { _, seg in
                            RoundedRectangle(cornerRadius: 1).fill(segColor(seg)).frame(height: 4)
                        }
                    }
                }
            }
        }
    }
    private func color(_ s: SectorInfo) -> Color {
        s.time.isEmpty ? .white.opacity(0.12) : s.overallBest ? Theme.purple : s.personalBest ? Theme.green : Theme.yellow
    }
    private func segColor(_ s: SegmentState) -> Color {
        switch s {
        case .none: .white.opacity(0.12)
        case .yellow: Theme.yellow
        case .green: Theme.green
        case .purple: Theme.purple
        case .pit: .blue
        }
    }
}
