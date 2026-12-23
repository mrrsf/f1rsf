import ActivityKit
import Foundation

/// Starts, updates and ends the Lock Screen and Dynamic Island display.
@MainActor final class RaceActivityController {
    static let shared = RaceActivityController()
    static var enabled: Bool { UserDefaults.standard.object(forKey: "pitwall.player.liveActivity") as? Bool != false }

    private var activity: Activity<RaceActivity>?
    private var last: RaceActivity.ContentState?
    private var sent = Date.distantPast
    private var failed = false
    private var background = 0

    /// Left behind if the app was closed mid-race.
    func clearOld() {
        guard activity == nil else { return }
        for old in Activity<RaceActivity>.activities { Task { await old.end(nil, dismissalPolicy: .immediate) } }
    }

    /// iOS only shows this outside the app, so update rarely while it's open.
    func show(title: String, session: String, state: RaceActivity.ContentState, inApp: Bool) {
        guard Self.enabled, !failed else { if activity != nil { end() }; return }
        if inApp && background > 0 {
            AppLog.add("island", "Updated \(background) times while the app was closed")
            background = 0
        }
        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(90))
        guard let activity else {
            guard inApp, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
            do {
                self.activity = try Activity.request(attributes: RaceActivity(title: title, session: session), content: content)
                AppLog.add("island", "Started")
            } catch {
                failed = true
                AppLog.add("island", "Couldn't start: \(error.localizedDescription)")
            }
            last = state
            sent = Date()
            return
        }
        let urgent = state.flag != last?.flag || state.focus.map(\.code) != last?.focus.map(\.code) || state.lap != last?.lap
        let wait: TimeInterval = inApp ? 30 : urgent ? 1 : 4
        guard state != last || Date().timeIntervalSince(sent) > 45, Date().timeIntervalSince(sent) > wait else { return }
        last = state
        sent = Date()
        if !inApp { background += 1 }
        Task { await activity.update(content) }
    }

    func end() {
        guard let activity else { return }
        self.activity = nil
        last = nil
        Task { await activity.end(nil, dismissalPolicy: .immediate) }
    }
}
