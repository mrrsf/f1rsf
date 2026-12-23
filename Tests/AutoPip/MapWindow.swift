import AVKit
import CoreText
import UIKit

/// iOS's own small window for a video in Apple's player, with the map drawn onto the picture.
/// iOS opens it by itself however the app is left. Each picture is copied from the player, the map is drawn on it,
/// and it's shown in a display layer that sits unseen behind the real video until the window opens.
@MainActor final class MapWindow: NSObject, AVPictureInPictureControllerDelegate, AVPictureInPictureSampleBufferPlaybackDelegate {
    /// The track and the next 45 seconds of every car, as written by `BroadcastMap.pictureMap`.
    struct Picture: Decodable {
        struct Car: Decodable { let id, name, color: String; let star: Bool; let at: [[Double]?] }
        let x, y, w, ratio, shade, from, step: Double
        let count: Int
        let path: [[Double]]
        let cars: [Car]
    }
    final class Screen: UIView {
        override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }
        var display: AVSampleBufferDisplayLayer { layer as! AVSampleBufferDisplayLayer }
    }

    let screen = Screen()
    private(set) var pip: AVPictureInPictureController?
    private let player: AVPlayer
    var map: () -> String? = { nil }
    var focus: () -> [String] = { [] }
    var log: (String) -> Void = { _ in }
    /// True from the moment the app starts to close until it's back.
    var changed: (Bool) -> Void = { _ in }
    /// The window froze or never got a picture, so the plain one is the better choice.
    var failed: () -> Void = {}
    /// Pictures a second while the app is open.
    var idlePace = 1.0
    /// Tell iOS the video has no end, so it shows no progress bar.
    var endless = false
    /// Ask iOS for the window the moment the app starts to close, as well as letting it decide.
    var push = false

    private var output: AVPlayerItemVideoOutput?
    private weak var item: AVPlayerItem?
    private var timer: Timer?
    private var picture: Picture?
    private var asked = Date.distantPast
    private(set) var pictures = 0
    /// The last clean picture and its time in the video, before any map is drawn on it.
    private(set) var latest: (CVPixelBuffer, Double)?
    private var closed = false
    private(set) var withMap = 0
    private var away = false
    private var leftAt = Date.distantPast
    private var leftTime = 0.0
    private var openedAt: Date?
    private var picturesWhenLeft = 0
    private var restoring = false
    private var pausedByHim = false
    private var wasPlaying = false
    private var resumed = 0
    private var problem = ""

    init(player: AVPlayer) {
        self.player = player
        super.init()
        screen.display.videoGravity = .resizeAspect
        screen.isUserInteractionEnabled = false
        guard AVPictureInPictureController.isPictureInPictureSupported() else { return }
        let pip = AVPictureInPictureController(contentSource: .init(sampleBufferDisplayLayer: screen.display, playbackDelegate: self))
        pip.delegate = self
        self.pip = pip
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(leaving), name: UIApplication.willResignActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(gone), name: UIApplication.didEnterBackgroundNotification, object: nil)
        center.addObserver(self, selector: #selector(back), name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    /// On: ready to take over whenever he leaves. Off: costs nothing.
    var enabled = false {
        didSet {
            guard enabled != oldValue else { return }
            offer()
            if enabled { pace(slow: true) } else { timer?.invalidate(); timer = nil; drop(); screen.display.flushAndRemoveImage() }
        }
    }

    /// Open by itself when he leaves. Off, only the button opens it.
    var automatic = false { didSet { if automatic != oldValue { offer() } } }
    private func offer() {
        pip?.canStartPictureInPictureAutomaticallyFromInline = enabled && automatic
        // Otherwise iOS pauses a video that isn't itself in the window.
        player.audiovisualBackgroundPlaybackPolicy = enabled && automatic ? .continuesIfPossible : .automatic
    }

    func end() {
        enabled = false
        NotificationCenter.default.removeObserver(self)
        if pip?.isPictureInPictureActive == true { pip?.stopPictureInPicture() }
        pip = nil
    }

    func toggle() {
        if pip?.isPictureInPictureActive == true { pip?.stopPictureInPicture(); return }
        player.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
        refresh(); pace(slow: false)
        pip?.startPictureInPicture()
    }

    // MARK: Leaving and coming back

    @objc private func leaving() {
        let open = pip?.isPictureInPictureActive == true
        guard enabled, automatic || open, !away else { return }
        away = true; closed = false
        leftAt = Date(); openedAt = open ? Date() : nil
        leftTime = player.currentTime().seconds
        picturesWhenLeft = pictures; withMap = 0; resumed = 0; problem = ""
        wasPlaying = player.timeControlStatus != .paused
        pausedByHim = false
        changed(true)
        refresh()
        pace(slow: false)
        if push && !open { pip?.startPictureInPicture() }
    }

    @objc private func gone() { closed = true }

    @objc private func back() {
        guard away else { return }
        away = false
        if pip?.isPictureInPictureActive == true { restoring = true; pip?.stopPictureInPicture() }
        changed(false)
        if enabled { pace(slow: true) }
        let seconds = Date().timeIntervalSince(leftAt), moved = player.currentTime().seconds - leftTime, drawn = pictures - picturesWhenLeft
        guard closed || openedAt != nil else { return }   // a screenshot or a glance at Control Centre
        let opened = openedAt.map { "opened after \(Int($0.timeIntervalSince(leftAt) * 1000)) ms" } ?? "didn't open"
        log("Map window \(opened). Away \(Int(seconds))s: race moved \(moved.isFinite ? Int(moved) : 0)s, \(drawn) pictures, \(withMap) with the map, resumed \(resumed)\(problem.isEmpty ? "" : ", " + problem)")
        if openedAt != nil, seconds > 8, wasPlaying, !pausedByHim, Double(drawn) < seconds * 5 { failed() }
    }

    // MARK: Pictures

    private func pace(slow: Bool) {
        timer?.invalidate()
        // One picture a second in the app keeps the window ready. Outside it runs at full speed.
        let timer = Timer(timeInterval: slow ? 1 / idlePace : 1 / 30, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.step() } }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        step()
    }

    private func drop() {
        if let output { item?.remove(output) }
        output = nil; item = nil; latest = nil
    }

    private func attach() -> AVPlayerItemVideoOutput? {
        guard let now = player.currentItem, now.status == .readyToPlay else { return nil }
        if now === item, let output { return output }
        drop()
        let size = now.presentationSize
        guard size.width > 1, size.height > 1 else { return nil }
        let width = min(1280, size.width), height = (width * size.height / size.width / 2).rounded() * 2
        let made = AVPlayerItemVideoOutput(pixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int((width / 2).rounded() * 2), kCVPixelBufferHeightKey as String: Int(height),
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ])
        now.add(made)
        output = made; item = now
        return made
    }

    private func step() {
        if away && wasPlaying && !pausedByHim && player.rate == 0 && resumed < 20 && Date().timeIntervalSince(leftAt) < 30,
           let item = player.currentItem, item.duration.isIndefinite || player.currentTime() < item.duration {
            resumed += 1
            player.play()
        }
        guard let output = attach() else { return }
        let time = output.itemTime(forHostTime: CACurrentMediaTime())
        guard output.hasNewPixelBuffer(forItemTime: time) || pictures == 0, let pixels = output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) else { return }
        let now = time.seconds
        if away || pip?.isPictureInPictureActive == true {
            let spare = picture.map { $0.from + $0.step * Double($0.count - 1) - now } ?? 0
            if spare < 30 || now < (picture?.from ?? .infinity) { refresh(after: spare > 0 && picture != nil ? 5 : 1) }
            latest = nil
            draw(on: pixels, at: now)
        } else { latest = (pixels, now) }
        show(pixels)
    }

    private func refresh(after wait: TimeInterval = 0) {
        guard Date().timeIntervalSince(asked) >= wait else { return }
        asked = Date()
        guard let text = map(), let made = try? JSONDecoder().decode(Picture.self, from: Data(text.utf8)) else { picture = nil; return }
        picture = made
    }

    private func show(_ pixels: CVPixelBuffer) {
        var format: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: pixels, formatDescriptionOut: &format)
        guard let format else { return }
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), decodeTimeStamp: .invalid)
        var made: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: pixels, formatDescription: format, sampleTiming: &timing, sampleBufferOut: &made)
        guard let made else { return }
        if let list = CMSampleBufferGetSampleAttachmentsArray(made, createIfNecessary: true) as? [NSMutableDictionary] {
            list.first?[kCMSampleAttachmentKey_DisplayImmediately] = true
        }
        if screen.display.status == .failed { problem = "display restarted"; screen.display.flush() }
        screen.display.enqueue(made)
        pictures += 1
    }

    /// Core Graphics rather than the graphics chip, which iOS doesn't let apps use once they're closed.
    private func draw(on pixels: CVPixelBuffer, at now: Double) {
        guard let map = picture else { return }
        CVPixelBufferLockBaseAddress(pixels, [])
        defer { CVPixelBufferUnlockBaseAddress(pixels, []) }
        let W = CGFloat(CVPixelBufferGetWidth(pixels)), H = CGFloat(CVPixelBufferGetHeight(pixels))
        guard let g = CGContext(data: CVPixelBufferGetBaseAddress(pixels), width: Int(W), height: Int(H), bitsPerComponent: 8,
                                bytesPerRow: CVPixelBufferGetBytesPerRow(pixels), space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return }
        withMap += 1
        // Top-left origin, like the map's own numbers.
        g.translateBy(x: 0, y: H); g.scaleBy(x: 1, y: -1)
        let size = W / 960
        let box = CGRect(x: map.x * W, y: map.y * H, width: map.w * W, height: map.w * W * map.ratio)
        g.addPath(CGPath(roundedRect: box, cornerWidth: 18 * size, cornerHeight: 18 * size, transform: nil)); g.clip()
        g.setFillColor(gray: 0, alpha: map.shade); g.fill(box)
        func at(_ p: [Double]) -> CGPoint { CGPoint(x: box.minX + p[0] * box.width, y: box.minY + p[1] * box.height) }
        let track = CGMutablePath()
        track.addLines(between: map.path.filter { $0.count > 1 }.map(at)); track.closeSubpath()
        g.setLineJoin(.round); g.setLineCap(.round)
        g.addPath(track); g.setLineWidth(9 * size); g.setStrokeColor(red: 0.227, green: 0.227, blue: 0.282, alpha: 1); g.strokePath()
        g.addPath(track); g.setLineWidth(2 * size); g.setStrokeColor(gray: 1, alpha: 0.55); g.strokePath()

        let k = (now - map.from) / map.step
        guard k.isFinite, k >= 0, k < Double(map.count - 1) else { return }
        let i = Int(k), f = k - Double(i), focus = focus()
        let cars: [(car: Picture.Car, on: Bool, p: CGPoint)] = map.cars.compactMap { car in
            guard car.at.indices.contains(i + 1), let a = car.at[i], let b = car.at[i + 1], a.count > 1, b.count > 1 else { return nil }
            return (car, focus.contains(car.id), at([a[0] + (b[0] - a[0]) * f, a[1] + (b[1] - a[1]) * f]))
        }.sorted { !$0.on && $1.on }
        for (car, on, p) in cars {
            let r = (on ? 10 : 7) * size, dot = CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)
            g.setFillColor(Self.color(car.color)); g.fillEllipse(in: dot)
            g.setLineWidth((on ? 4 : 2) * size); g.setStrokeColor(gray: on ? 1 : 0, alpha: on ? 1 : 0.7); g.strokeEllipse(in: dot)
            guard on || car.star else { continue }
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: car.name, attributes: [
                .font: UIFont.boldSystemFont(ofSize: 20 * size), .foregroundColor: UIColor.white]))
            let width = CTLineGetBoundsWithOptions(line, []).width
            let left = min(p.x + 11 * size, box.maxX - width - 12 * size), top = max(p.y - 25 * size, box.minY + 2)
            g.setFillColor(gray: 0, alpha: 0.7); g.fill(CGRect(x: left, y: top, width: width + 10 * size, height: 24 * size))
            g.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
            g.textPosition = CGPoint(x: left + 5 * size, y: top + 19 * size)
            CTLineDraw(line, g)
        }
    }

    private static func color(_ hex: String) -> CGColor {
        let n = Int(hex.replacingOccurrences(of: "#", with: ""), radix: 16) ?? 0x888888
        return CGColor(red: CGFloat(n >> 16 & 255) / 255, green: CGFloat(n >> 8 & 255) / 255, blue: CGFloat(n & 255) / 255, alpha: 1)
    }

    // MARK: iOS's window

    func pictureInPictureControllerDidStartPictureInPicture(_ c: AVPictureInPictureController) { openedAt = Date(); c.invalidatePlaybackState() }
    func pictureInPictureController(_ c: AVPictureInPictureController, failedToStartPictureInPictureWithError error: Error) {
        problem = "refused (\((error as NSError).code))"
        log("Map window refused: \((error as NSError).domain) \((error as NSError).code)")
        if !away && enabled { pace(slow: true) }
    }
    func pictureInPictureController(_ c: AVPictureInPictureController, restoreUserInterfaceForPictureInPictureStopWithCompletionHandler done: @escaping (Bool) -> Void) {
        restoring = true
        done(true)
    }
    func pictureInPictureControllerDidStopPictureInPicture(_ c: AVPictureInPictureController) {
        // Closed with its X while he's in another app.
        if !restoring && UIApplication.shared.applicationState == .background { pausedByHim = true; player.pause() }
        restoring = false
        if !away && enabled { pace(slow: true) }
    }
    func pictureInPictureController(_ c: AVPictureInPictureController, setPlaying playing: Bool) {
        pausedByHim = !playing
        if playing { wasPlaying = true; player.play() } else { player.pause() }
        c.invalidatePlaybackState()
    }
    func pictureInPictureControllerTimeRangeForPlayback(_ c: AVPictureInPictureController) -> CMTimeRange {
        // The layer's clock is the phone's, so place the recording around it.
        guard !endless, let length = player.currentItem?.duration, length.isNumeric else { return CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity) }
        return CMTimeRange(start: CMClockGetTime(CMClockGetHostTimeClock()) - player.currentTime(), duration: length)
    }
    func pictureInPictureControllerIsPlaybackPaused(_ c: AVPictureInPictureController) -> Bool { player.timeControlStatus == .paused }
    func pictureInPictureController(_ c: AVPictureInPictureController, didTransitionToRenderSize size: CMVideoDimensions) {}
    func pictureInPictureController(_ c: AVPictureInPictureController, skipByInterval interval: CMTime, completion: @escaping () -> Void) {
        player.seek(to: player.currentTime() + interval, toleranceBefore: .zero, toleranceAfter: .zero) { _ in
            Task { @MainActor in c.invalidatePlaybackState(); completion() }
        }
    }
}
