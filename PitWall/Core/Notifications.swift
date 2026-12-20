import Foundation
import UserNotifications
import BackgroundTasks

/// Local notifications only (no server needed): reminders before sessions, and a "results are in"
/// alert checked during background refresh.
@MainActor
enum Notifications {
    static let refreshTaskId = "com.rsf.pitwall.refresh"

    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    static func reschedule(races: [Jolpica.Race], settings: AppSettings) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("session-") }
        center.removePendingNotificationRequests(withIdentifiers: pending)
        guard settings.notificationsOn else { return }
        let lead = TimeInterval(settings.notifyLeadMinutes * 60)
        let sessions = races.flatMap(\.sessions)
            .filter { $0.start.addingTimeInterval(-lead) > Date() && (settings.notifyAllSessions || $0.kind.isMajor) }
            .sorted { $0.start < $1.start }
            .prefix(50) // iOS keeps at most 64 pending
        for s in sessions {
            let content = UNMutableNotificationContent()
            content.title = "\(s.race.shortName) \(s.kind.rawValue)"
            content.body = settings.notifyLeadMinutes == 0 ? "Starting now. Open the live map."
                : "Starts in \(settings.notifyLeadMinutes) minutes, at \(s.start.formatted(date: .omitted, time: .shortened))."
            content.sound = .default
            content.interruptionLevel = s.kind == .race ? .timeSensitive : .active
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: s.start.addingTimeInterval(-lead))
            let req = UNNotificationRequest(identifier: "session-\(s.id)", content: content,
                                            trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
            try? await center.add(req)
        }
    }

    static func scheduleBackgroundRefresh() {
        let req = BGAppRefreshTaskRequest(identifier: refreshTaskId)
        req.earliestBeginDate = Date().addingTimeInterval(3 * 3600)
        try? BGTaskScheduler.shared.submit(req)
    }

    /// Called from background refresh: posts the latest race winner once, and refreshes reminders.
    static func backgroundCheck() async {
        let settings = AppSettings.shared
        scheduleBackgroundRefresh()
        guard let races = try? await Jolpica.schedule() else { return }
        await reschedule(races: races, settings: settings)
        guard settings.notificationsOn, settings.notifyResults, !settings.spoilerFree else { return }
        guard let last = races.last(where: { ($0.raceDate ?? .distantFuture) < Date() }),
              let res = try? await Jolpica.results(season: last.season, round: last.round),
              let results = res.Results, let winner = results.first else { return }
        let key = "notified-\(last.id)"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        let content = UNMutableNotificationContent()
        content.title = "\(last.shortName) GP result"
        var body = "\(winner.Driver.fullName) wins for \(winner.Constructor?.name ?? "")."
        if let fav = settings.favoriteDriverCode, let mine = results.first(where: { $0.Driver.code == fav }), mine.Driver.code != winner.Driver.code {
            body += " \(mine.Driver.familyName) finished P\(mine.positionText ?? "?")."
        }
        content.body = body
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: key, content: content, trigger: nil))
    }
}
