import UIKit
import AVKit

// The app's own MapWindow with a video in Apple's player: does iOS open it on leaving, does it keep moving, and is the map in it?
final class Launch: UIResponder, UIApplicationDelegate {}
final class Video: UIView { override class var layerClass: AnyClass { AVPlayerLayer.self } }
@objc(Check) final class Check: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    var player: AVPlayer!
    var map: MapWindow!
    var plain: AVPictureInPictureController?
    let mode = CommandLine.arguments.dropFirst().first ?? "keep"
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        player = AVPlayer(url: Bundle.main.url(forResource: "clip", withExtension: "mp4")!)
        let frame = CGRect(x: 20, y: 60, width: 720, height: 405)
        let root = UIViewController(); root.view.backgroundColor = .darkGray
        let video = Video(frame: frame); let layer = video.layer as! AVPlayerLayer; layer.player = player
        map = MapWindow(player: player, source: video)
        root.view.addSubview(video)
        window = UIWindow(windowScene: scene); window?.rootViewController = root; window?.makeKeyAndVisible()
        map.map = { [player] in
            let from = max(0, player!.currentTime().seconds - 2)
            let at = (0..<94).map { i -> String in let t = (from + Double(i) * 0.5) * 0.05; return "[\(0.5 + 0.38 * cos(t)),\(0.5 + 0.38 * sin(t))]" }.joined(separator: ",")
            let path = (0..<60).map { "[\(0.5 + 0.38 * cos(Double($0) / 60 * 2 * .pi)),\(0.5 + 0.38 * sin(Double($0) / 60 * 2 * .pi))]" }.joined(separator: ",")
            return "{\"x\":0.6,\"y\":0.05,\"w\":0.38,\"ratio\":0.82,\"shade\":0.5,\"from\":\(from),\"step\":0.5,\"count\":94,\"path\":[\(path)],\"cars\":[{\"id\":\"1\",\"name\":\"NOR\",\"color\":\"#FF8000\",\"star\":false,\"at\":[\(at)]}]}"
        }
        map.focus = { ["1"] }
        map.log = { print("CHECK LOG \($0)") }
        map.changed = { [mode] on in print("CHECK away \(on)"); if mode == "detach" { layer.player = on ? nil : self.player } }
        map.failed = { print("CHECK FAILED") }
        map.enabled = true; map.automatic = true
        if mode == "both" { plain = AVPictureInPictureController(playerLayer: layer); plain?.canStartPictureInPictureAutomaticallyFromInline = false }
        if mode.hasPrefix("button") { if mode == "button-both" { plain = AVPictureInPictureController(playerLayer: layer); plain?.canStartPictureInPictureAutomaticallyFromInline = false }; Task { try? await Task.sleep(for: .seconds(6)); self.map.toggle() } }
        player.play()
        Task {
            for i in 0..<55 {
                try? await Task.sleep(for: .seconds(1))
                print("CHECK \(i) plain \(plain?.isPictureInPictureActive == true) state \(UIApplication.shared.applicationState.rawValue) pip \(map.pip?.isPictureInPictureActive == true) possible \(map.pip?.isPictureInPicturePossible == true) pictures \(map.pictures) withMap \(map.withMap) time \(Int(player.currentTime().seconds)) rate \(player.rate)")
            }
            print("CHECK DONE"); exit(0)
        }
    }
}
setvbuf(stdout, nil, _IONBF, 0)
UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil, NSStringFromClass(Launch.self))
