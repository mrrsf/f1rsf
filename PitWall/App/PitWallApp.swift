import SwiftUI

@main
struct PitWallApp: App {
    @State private var settings = AppSettings.shared
    @State private var season = SeasonStore()
    @State private var live = LiveTimingStore()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(settings)
                .environment(season)
                .environment(live)
                .overlay(alignment: .top) {
                    UpdateBanner().animation(.spring(response: 0.4, dampingFraction: 0.8), value: Updater.shared.newVersion)
                }
                .onAppear { Updater.shared.check(); RaceActivityController.shared.clearOld() }
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
                .task {
                    await season.load()
                    await Notifications.reschedule(races: season.races, settings: settings)
                    Notifications.scheduleBackgroundRefresh()
                }
        }
        .onChange(of: phase) { _, p in
            AppLog.add("app", "Phase: \(p)")
            if p == .active { Task { await season.load(force: true) }; Updater.shared.check() }
            // Keep the feed while the app is open; drop it in the background to save battery.
            if p == .background, live.isRunning { live.stop() }
        }
        .backgroundTask(.appRefresh(Notifications.refreshTaskId)) {
            await Notifications.backgroundCheck()
        }
    }
}

enum RootTab: Hashable { case home, live, watch, standings, more }

struct RootView: View {
    @Environment(AppSettings.self) private var settings
    @State private var tab: RootTab = .home
    @State private var hub = PlayerHub.shared

    var body: some View {
        if !settings.onboarded {
            OnboardingView()
        } else {
            ZStack {
            TabView(selection: $tab) {
                HomeView(tab: $tab)
                    .tabItem { Label("Home", systemImage: "house.fill") }.tag(RootTab.home)
                LiveTab()
                    .tabItem { Label("Live", systemImage: "dot.radiowaves.left.and.right") }.tag(RootTab.live)
                NavigationStack { WatchView() }
                    .tabItem { Label("Watch", systemImage: "play.tv.fill") }.tag(RootTab.watch)
                StandingsView()
                    .tabItem { Label("Standings", systemImage: "trophy.fill") }.tag(RootTab.standings)
                MoreView()
                    .tabItem { Label("More", systemImage: "ellipsis.circle.fill") }.tag(RootTab.more)
            }
            .allowsHitTesting(!hub.isFull).accessibilityHidden(hub.isFull)
            if let item = hub.item {
                PlayerHost(item: item).transition(.move(edge: .bottom).combined(with: .opacity)).zIndex(1)
            }
            }
            .alert("Show speeds in mph or km/h?", isPresented: .constant(!settings.unitsChosen)) {
                Button("mph") { settings.mph = true }
                Button("km/h") { settings.mph = false }
            } message: { Text("You can change this in Settings.") }
        }
    }
}
