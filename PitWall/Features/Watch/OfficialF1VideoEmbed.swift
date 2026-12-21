import SwiftUI

/// Formula 1's public uploads playlist displayed through YouTube's documented iframe player.
/// The configured base URL supplies the required app bundle ID as the player Referer.
struct OfficialF1VideoEmbed: View {
    private let playlistID = "UUB_qr75-ydFVKSF9Dmo6izg"
    @StateObject private var state = InAppPlayerState()
    @Environment(\.openURL) private var openURL

    var body: some View {
        ZStack {
            InAppWebView(source: .youtubePlaylist(playlistID), state: state)

            if state.isLoading {
                ProgressView("Loading official F1 videos…")
                    .padding(10)
                    .background(.regularMaterial, in: Capsule())
            }

            if state.errorMessage != nil {
                VStack(spacing: 8) {
                    Text("The YouTube player did not load").font(.caption.bold())
                    Button("Retry") { state.retry() }.font(.caption)
                    Button("Open on YouTube") {
                        openURL(URL(string: "https://www.youtube.com/playlist?list=\(playlistID)")!)
                    }.font(.caption)
                }
                .padding(12)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .background(.black)
    }
}
