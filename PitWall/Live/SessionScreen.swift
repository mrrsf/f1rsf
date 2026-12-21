import SwiftUI

/// The session screen used for both live sessions and replays. Adapts to the width it gets:
/// map above the tower on a normal iPhone, side by side on the Duo's inner screen and in landscape.
struct SessionScreen<Controls: View>: View {
    var state: SessionState
    var onSelect: ((String?) -> Void)? = nil
    @ViewBuilder var controls: Controls
    @Environment(AppSettings.self) private var settings
    @State private var selected: String?
    @State private var tab: Tab = .timing
    @State private var lastFlag: TrackFlag = .unknown
    @State private var feedsOpen = false

    enum Tab: String, CaseIterable {
        case timing = "Timing", strategy = "Tyres", raceControl = "Control", radio = "Radio", weather = "Weather"
    }

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width >= 600
            VStack(spacing: 0) {
                topBar
                if wide { wideLayout(geo.size) } else { narrowLayout(geo.size) }
                controls
            }
        }
        .background(Theme.background)
        .onChange(of: selected) { _, s in onSelect?(s) }
        .sensoryFeedback(.warning, trigger: state.flag) { old, new in new.isNeutralised && old != new }
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(state.title.isEmpty ? "Live" : state.title).font(.headline).lineLimit(1)
                Text([state.sessionName, state.subtitle].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(Theme.secondaryText).lineLimit(1)
            }
            Spacer(minLength: 4)
            if state.flag != .unknown { FlagPill(flag: state.flag) }
            if onSelect == nil { SessionVideoButton() }
            lapOrClock
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
    }

    @ViewBuilder private var lapOrClock: some View {
        if let lap = state.currentLap, state.isRace {
            HStack(spacing: 2) {
                Text("LAP").font(.system(size: 9, weight: .heavy)).foregroundStyle(Theme.secondaryText)
                Text("\(lap)").font(.system(size: 17, weight: .heavy, design: .rounded)).monospacedDigit()
                if let t = state.totalLaps { Text("/\(t)").font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundStyle(Theme.secondaryText) }
            }
            .padding(.horizontal, 10).padding(.vertical, 5).background(Theme.card, in: Capsule())
        } else if state.clockRemaining != nil {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                let r = Int(state.remaining(at: ctx.date) ?? 0)
                Text(String(format: "%d:%02d:%02d", r / 3600, (r % 3600) / 60, r % 60))
                    .font(.system(size: 15, weight: .heavy, design: .rounded)).monospacedDigit()
                    .padding(.horizontal, 10).padding(.vertical, 5).background(Theme.card, in: Capsule())
            }
        }
    }

    private var mapBlock: some View {
        ZStack(alignment: .topLeading) {
            TrackMapView(state: state, selected: $selected, favoriteCode: settings.favoriteDriverCode)
            if state.circuit != nil {
                Text(state.positionsAreExact ? "GPS" : "ESTIMATED")
                    .font(.system(size: 9, weight: .heavy)).tracking(1)
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(10)
                    .help(state.positionsAreExact ? "Exact car positions" : "Positions estimated from live timing")
            }
            if state.flag.isNeutralised {
                Text(state.flag.label.uppercased())
                    .font(.caption.weight(.heavy)).tracking(1.5)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Theme.flag(state.flag), in: Capsule())
                    .foregroundStyle(state.flag == .red ? Color.white : Color.black)
                    .frame(maxWidth: .infinity, alignment: .center).padding(.top, 10)
            }
        }
        .background(
            RadialGradient(colors: [Color(hex: "1C1C28"), Theme.background], center: .center, startRadius: 10, endRadius: 400)
        )
    }

    /// One line with the newest race control message; tap to open the feeds.
    private var ticker: some View {
        Button { withAnimation(.snappy) { feedsOpen.toggle() } } label: {
            HStack(spacing: 8) {
                Image(systemName: "flag.fill").font(.caption).foregroundStyle(Theme.secondaryText)
                Text(state.raceControl.first?.message.capitalized ?? "Race control, radio, weather and tyres")
                    .font(.caption).lineLimit(1).foregroundStyle(.white.opacity(0.85))
                Spacer(minLength: 4)
                Image(systemName: feedsOpen ? "chevron.down" : "chevron.up").font(.caption.bold()).foregroundStyle(Theme.secondaryText)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func panel(_ s: String, maxHeight: CGFloat) -> some View {
        ScrollView {
            DriverPanel(state: state, number: s) { withAnimation { selected = nil } }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: maxHeight)
        .fixedSize(horizontal: false, vertical: true)
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    /// Phone: the map keeps about half the screen; the driver card sits above the tower instead of over the map.
    private func narrowLayout(_ size: CGSize) -> some View {
        VStack(spacing: 8) {
            mapBlock.frame(height: max(260, min(size.width * 1.05, size.height * 0.5)))
            Picker("", selection: $tab) { ForEach(Tab.allCases, id: \.self) { Text($0.rawValue) } }
                .pickerStyle(.segmented).padding(.horizontal, 10)
            if let s = selected, tab == .timing { panel(s, maxHeight: size.height * 0.3).padding(.horizontal, 8) }
            tabContent(wide: false)
        }
    }

    /// Wide (Duo inner screen, landscape): the map gets the whole left side. Feeds fold into a one-line
    /// ticker, and the driver card goes on top of the tower, so the map never shrinks.
    private func wideLayout(_ size: CGSize) -> some View {
        HStack(spacing: 0) {
            VStack(spacing: 8) {
                mapBlock
                VStack(spacing: 6) {
                    ticker
                    if feedsOpen {
                        Picker("", selection: $tab) {
                            ForEach([Tab.raceControl, .strategy, .radio, .weather], id: \.self) { Text($0.rawValue) }
                        }
                        .pickerStyle(.segmented)
                        ScrollView { VStack(alignment: .leading) { feed(tab == .timing ? .raceControl : tab) }.padding(.horizontal, 4) }
                            .frame(height: size.height * 0.3)
                    }
                }
                .padding(.horizontal, 10).padding(.bottom, 6)
            }
            .frame(width: size.width * (size.width > 900 ? 0.52 : 0.5))
            Divider().overlay(Theme.hairline)
            VStack(spacing: 6) {
                if let s = selected { panel(s, maxHeight: size.height * 0.48).padding(.horizontal, 8).padding(.top, 6) }
                TimingTowerView(state: state, selected: $selected, wide: size.width > 900, favoriteCode: settings.favoriteDriverCode)
            }
            .animation(.snappy, value: selected)
        }
        .onAppear { if tab == .timing { tab = .raceControl } }
    }

    @ViewBuilder private func tabContent(wide: Bool) -> some View {
        switch tab {
        case .timing:
            TimingTowerView(state: state, selected: $selected, wide: false, favoriteCode: settings.favoriteDriverCode)
        default:
            ScrollView { VStack(alignment: .leading) { feed(tab) }.padding(.horizontal, 14) }
        }
    }

    @ViewBuilder private func feed(_ t: Tab) -> some View {
        switch t {
        case .strategy: StrategyChart(state: state).padding(.vertical, 8)
        case .raceControl: RaceControlList(state: state)
        case .radio: RadioList(state: state)
        case .weather:
            WeatherStrip(weather: state.weather).padding(.vertical, 12)
            if state.weather == nil { Text("No weather data yet").foregroundStyle(Theme.secondaryText) }
        case .timing: EmptyView()
        }
    }
}
