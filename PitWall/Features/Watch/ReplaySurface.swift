import SwiftUI
import AVKit

/// The replay uses the same time source for transport and the track map.
struct ReplaySurface: UIViewRepresentable {
    let player: AVPlayer
    let clock: VideoClock

    final class Surface: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var video: AVPlayerLayer { layer as! AVPlayerLayer }
    }
    func makeUIView(context: Context) -> Surface {
        let view = Surface()
        view.video.videoGravity = .resizeAspect
        view.video.player = player
        if AVPictureInPictureController.isPictureInPictureSupported() {
            clock.pip = AVPictureInPictureController(playerLayer: view.video)
        }
        return view
    }
    func updateUIView(_ view: Surface, context: Context) { view.video.player = player }
    static func dismantleUIView(_ view: Surface, coordinator: ()) { view.video.player = nil }
}

extension VideoClock {
    func startReplay(_ url: URL, at position: Double) {
        reset()
        let item = AVPlayerItem(url: url)
        let player = AVPlayer(playerItem: item)
        player.allowsExternalPlayback = true
        native = player
        tick.buffering = true
        AppLog.add("video", "Suzuka • starting native HLS")
        if position > 0 && position.isFinite {
            player.seek(to: CMTime(seconds: position, preferredTimescale: 600))
        }
        player.play()
    }

    func observeReplay(_ player: AVPlayer) async -> Bool {
        var stalled = 0
        var began = false
        var previous = -1.0
        while !Task.isCancelled, native === player, let item = player.currentItem {
            if item.status == .failed || player.status == .failed {
                let error = (item.error ?? player.error) as NSError?
                AppLog.add("video", "AVPlayer failed, code \(error?.code ?? 0), HTTP \(item.errorLog()?.events.last?.errorStatusCode ?? 0)")
                return false
            }
            let time = player.currentTime().seconds
            let duration = item.duration.seconds
            let current = time.isFinite ? max(0, time) : 0
            let length = duration.isFinite ? max(0, duration) : 0
            let waiting = player.timeControlStatus == .waitingToPlayAtSpecifiedRate
            let playing = player.timeControlStatus == .playing
            if !ready && item.status == .readyToPlay {
                ready = true
                AppLog.add("video", "Native replay ready, duration \(Int(min(length, 604800)))s")
            }
            if playing && current > 0 && !began {
                began = true
                AppLog.add("video", "Native playback started")
            }
            if !ready || waiting || (playing && previous == current) { stalled += 1 }
            else { stalled = 0 }
            if stalled == 40 { AppLog.add("video", "Waiting for video for 10s") }
            if stalled >= 180 {
                AppLog.add("video", "Native playback stalled for 45s")
                return false
            }
            previous = current
            let next = Tick(time: current, duration: length, running: playing,
                            buffering: !ready || waiting, muted: player.isMuted)
            if next != tick { tick = next }
            do { try await Task.sleep(for: .milliseconds(250)) } catch { break }
        }
        return true
    }
}
