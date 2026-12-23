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
            clock.pip?.canStartPictureInPictureAutomaticallyFromInline = UserDefaults.standard.object(forKey: "pitwall.player.autoPip") as? Bool != false
        }
        return view
    }
    func updateUIView(_ view: Surface, context: Context) { view.video.player = player }
    static func dismantleUIView(_ view: Surface, coordinator: ()) { view.video.player = nil }
}

extension VideoClock {
    func startReplay(_ url: URL, at position: Double) {
        reset()
        replaySource = url
        resumeAt = position
        let player = AVPlayer()
        native = player
        tick.buffering = true
        videoStage = "Preparing replay…"
        if RacingLap.japanMP4.contains(url.absoluteString) {
            AppLog.add("video", "Starting native Suzuka MP4 on \(url.host ?? "archive")")
            videoStage = "Starting Sky Sports…"
            installReplay(url, on: player)
        }
    }


    private func installReplay(_ url: URL, on player: AVPlayer) {
        let item = AVPlayerItem(url: url)
        item.preferredForwardBufferDuration = 10
        player.replaceCurrentItem(with: item)
        if resumeAt > 0 && resumeAt.isFinite {
            player.seek(to: CMTime(seconds: resumeAt, preferredTimescale: 600), completionHandler: { _ in })
        }
        player.play()
    }

    func observeReplay(_ player: AVPlayer) async -> Bool {
        guard native === player, let source = replaySource else { return true }
        if player.currentItem == nil {
            replayBuffer?.stop()
            let buffer = ReplayBuffer()
            replayBuffer = buffer
            let url: URL
            do {
                url = try await buffer.prepare(source, at: resumeAt) { [weak self] stage in
                    guard let self, self.native === player else { return }
                    self.videoStage = stage
                    AppLog.add("video", stage)
                }
            } catch {
                buffer.stop()
                guard !Task.isCancelled, native === player else { return true }
                let code = (error as NSError).code
                if buffer.expired || [NSURLErrorTimedOut, NSURLErrorNetworkConnectionLost, NSURLErrorNotConnectedToInternet, NSURLErrorCannotConnectToHost, NSURLErrorCannotFindHost].contains(code) {
                    startupFailure = buffer.stage + (buffer.expired || code == NSURLErrorTimedOut ? " timed out" : " connection failed")
                    AppLog.add("video", "\(buffer.stage) startup stopped, budget expired \(buffer.expired), code \(code)")
                    return false
                }
                AppLog.add("video", "Buffer failed code \((error as NSError).code), trying direct HLS")
                url = source
            }
            guard native === player, !Task.isCancelled else { buffer.stop(); return true }
            videoStage = "Starting video…"
            installReplay(url, on: player)
        }
        var stalled = 0
        var began = false
        var previous = -1.0
        while !Task.isCancelled, native === player, let item = player.currentItem {
            if item.status == .failed || player.status == .failed {
                let error = (item.error ?? player.error) as NSError?
                let underlying = error?.userInfo[NSUnderlyingErrorKey] as? NSError
                AppLog.add("video", "AVPlayer \(error?.domain ?? "unknown") \(error?.code ?? 0), cause \(underlying?.domain ?? "unknown") \(underlying?.code ?? 0)")
                for event in item.errorLog()?.events.suffix(3) ?? [] {
                    AppLog.add("video", "Media error \(event.errorDomain) \(event.errorStatusCode)")
                }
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
                videoStage = "Buffering video…"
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
