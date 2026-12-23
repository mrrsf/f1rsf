import ActivityKit
import Foundation

/// What the Lock Screen and Dynamic Island show while a race plays. Shared by the app and its widget.
struct RaceActivity: ActivityAttributes {
    struct Car: Codable, Hashable {
        var position: Int
        var code: String
        var color: String
        var note: String
    }
    struct ContentState: Codable, Hashable {
        var lap: Int?
        var total: Int?
        var preRace = false
        var flag: String?
        var flagColor = "FFFFFF"
        var top: [Car] = []
        /// On screen or being talked about, two at most.
        var focus: [Car] = []
    }
    var title: String
    var session: String
}
