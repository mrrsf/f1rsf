import WebKit
import Vision
import CoreImage
import AVFoundation

/// Inspect only visible captions on device. Never save or transmit the snapshot.
enum CaptionReader {
    private static let context = CIContext()
    /// True when the last picture was all black, which web players can return for protected or hardware video.
    @MainActor private(set) static var blind = false
    @MainActor static func read(_ clock: VideoClock, lap: Bool = true) async -> BroadcastCue? {
        if let player = clock.native, let item = player.currentItem {
            if clock.output == nil {
                let output = AVPlayerItemVideoOutput(pixelBufferAttributes: nil)
                item.add(output)
                clock.output = output
            }
            let time = player.currentTime()
            guard let pixel = clock.output?.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) else { return nil }
            let frame = CIImage(cvPixelBuffer: pixel)
            let factor = min(1, 1280 / max(frame.extent.width, 1))
            let scaled = frame.transformed(by: CGAffineTransform(scaleX: factor, y: factor))
            guard let image = context.createCGImage(scaled, from: scaled.extent) else { return nil }
            blind = isBlack(image)
            if blind { return nil }
            return await recognize(image, lap: lap)
        }
        if let image = await clock.still() {
            blind = isBlack(image)
            if blind { return nil }
            return await recognize(image, lap: lap)
        }
        guard let web = clock.web else { return nil }
        return await read(web, lap: lap)
    }
    @MainActor static func read(_ web: WKWebView, lap: Bool) async -> BroadcastCue? {
        guard web.window != nil, web.bounds.width > 0 else { return nil }
        let config = WKSnapshotConfiguration()
        config.snapshotWidth = NSNumber(value: min(640, web.bounds.width))
        guard let image = try? await web.takeSnapshot(configuration: config).cgImage else { return nil }
        blind = isBlack(image)
        if blind { return nil }
        return await recognize(image, lap: lap)
    }

    private static func isBlack(_ image: CGImage) -> Bool {
        var pixels = [UInt8](repeating: 0, count: 32 * 18)
        return pixels.withUnsafeMutableBytes { bytes in
            guard let small = CGContext(data: bytes.baseAddress, width: 32, height: 18, bitsPerComponent: 8, bytesPerRow: 32,
                                        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            small.draw(image, in: CGRect(x: 0, y: 0, width: 32, height: 18))
            return bytes.allSatisfy { $0 < 14 }
        }
    }

    /// The lap in an enlarged picture of the timing tower's corner.
    static func lap(in corner: CGImage) async -> Int? {
        await Task.detached(priority: .utility) {
            let found = text(in: CGRect(x: 0, y: 0, width: 1, height: 1), of: corner) ?? []
            let lines = found.sorted { abs($0.box.midY - $1.box.midY) > 0.04 ? $0.box.midY > $1.box.midY : $0.box.minX < $1.box.minX }
            return BroadcastCue(lower: "", upper: lines.map(\.text).joined(separator: " ")).lap
        }.value
    }

    private static func recognize(_ image: CGImage, lap: Bool) async -> BroadcastCue? {
        return await Task.detached(priority: .utility) {
            // Read only the caption strip and the lap/clock corner. Areas are fractions with a bottom-left origin.
            guard let lower = text(in: CGRect(x: 0.2, y: 0, width: 0.8, height: 0.42), of: image, sure: 0.4) else { return nil as BroadcastCue? }
            guard let upper = lap ? text(in: CGRect(x: 0, y: 0.72, width: 0.6, height: 0.28), of: image) : [] else { return nil }
            return BroadcastCue(
                lower: lower.filter { $0.box.midY < 0.37 && $0.box.minX > 0.22 && $0.box.midX < 0.92 }.map(\.text).joined(separator: " "),
                upper: upper.filter { $0.box.midY > 0.77 && $0.box.midX < 0.37 }.map(\.text).joined(separator: " "))
        }.value
    }

    /// Names are checked against the grid afterwards, so captions can accept a less certain reading.
    private static func text(in area: CGRect, of image: CGImage, sure: Float = 0.65) -> [(text: String, box: CGRect)]? {
        let w = CGFloat(image.width), h = CGFloat(image.height)
        guard let crop = image.cropping(to: CGRect(x: area.minX * w, y: (1 - area.maxY) * h, width: area.width * w, height: area.height * h)) else { return nil }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US"]
        request.minimumTextHeight = Float(0.014 / area.height)
        do { try VNImageRequestHandler(cgImage: crop, options: [:]).perform([request]) } catch { return nil }
        return (request.results ?? []).compactMap { found in
            guard let best = found.topCandidates(1).first, best.confidence > sure else { return nil }
            let b = found.boundingBox
            return (best.string, CGRect(x: area.minX + b.minX * area.width, y: area.minY + b.minY * area.height,
                                        width: b.width * area.width, height: b.height * area.height))
        }
    }
}
