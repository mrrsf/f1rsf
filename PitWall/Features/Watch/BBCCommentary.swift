import SwiftUI

/// Free English radio commentary of every session (BBC holds the UK audio rights 2025–27).
/// Races are usually on 5 Live; practice and qualifying often on 5 Sports Extra.
enum BBCCommentary {
    static let fiveLive = URL(string: "https://www.bbc.co.uk/sounds/play/live:bbc_radio_five_live")!
    static let sportsExtra = URL(string: "https://www.bbc.co.uk/sounds/play/live:bbc_five_live_sports_extra")!
    static let sportsExtra2 = URL(string: "https://www.bbc.co.uk/sounds/play/live:bbc_five_live_sports_extra_2")!
}

struct BBCCommentaryMenu<Label: View>: View {
    @Environment(\.openURL) private var openURL
    @ViewBuilder var label: Label
    var body: some View {
        Menu {
            Button("BBC Radio 5 Live (races)") { openURL(BBCCommentary.fiveLive) }
            Button("5 Sports Extra (practice, qualifying)") { openURL(BBCCommentary.sportsExtra) }
            Button("5 Sports Extra 2") { openURL(BBCCommentary.sportsExtra2) }
        } label: { label }
    }
}
