import WebKit
import Vision
import CoreImage
import AVFoundation

/// Inspect only visible captions on device. Never save or transmit the snapshot.
enum CaptionReader {
    private static let context = CIContext()
    @MainActor static func read(_ clock: VideoClock) async -> BroadcastCue? {
        if let player = clock.native, let item = player.currentItem {
            if clock.output == nil {
                let output = AVPlayerItemVideoOutput(pixelBufferAttributes: nil)
                item.add(output)
                clock.output = output
            }
            let time = player.currentTime()
            guard let pixel = clock.output?.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) else { return nil }
            let frame = CIImage(cvPixelBuffer: pixel)
            let factor = min(1, 640 / max(frame.extent.width, 1))
            let scaled = frame.transformed(by: CGAffineTransform(scaleX: factor, y: factor))
            guard let image = context.createCGImage(scaled, from: scaled.extent) else { return nil }
            return await recognize(image)
        }
        guard let web = clock.web else { return nil }
        return await read(web)
    }
    @MainActor static func read(_ web: WKWebView) async -> BroadcastCue? {
        guard web.window != nil, web.bounds.width > 0 else { return nil }
        let config = WKSnapshotConfiguration()
        config.snapshotWidth = NSNumber(value: min(640, web.bounds.width))
        guard let image = try? await web.takeSnapshot(configuration: config).cgImage else { return nil }
        return await recognize(image)
    }

    private static func recognize(_ image: CGImage) async -> BroadcastCue? {
        return await Task.detached(priority: .utility) {
            // Read only the caption strip and the lap/clock corner. Areas are fractions with a bottom-left origin.
            guard let lower = text(in: CGRect(x: 0.2, y: 0, width: 0.8, height: 0.42), of: image),
                  let upper = text(in: CGRect(x: 0, y: 0.72, width: 0.6, height: 0.28), of: image) else { return nil as BroadcastCue? }
            return BroadcastCue(
                lower: lower.filter { $0.box.midY < 0.37 && $0.box.minX > 0.22 && $0.box.midX < 0.92 }.map(\.text).joined(separator: " "),
                upper: upper.filter { $0.box.midY > 0.77 && $0.box.midX < 0.37 }.map(\.text).joined(separator: " "))
        }.value
    }

    private static func text(in area: CGRect, of image: CGImage) -> [(text: String, box: CGRect)]? {
        let w = CGFloat(image.width), h = CGFloat(image.height)
        guard let crop = image.cropping(to: CGRect(x: area.minX * w, y: (1 - area.maxY) * h, width: area.width * w, height: area.height * h)) else { return nil }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US"]
        request.minimumTextHeight = Float(0.014 / area.height)
        do { try VNImageRequestHandler(cgImage: crop, options: [:]).perform([request]) } catch { return nil }
        return (request.results ?? []).compactMap { found in
            guard let best = found.topCandidates(1).first, best.confidence > 0.65 else { return nil }
            let b = found.boundingBox
            return (best.string, CGRect(x: area.minX + b.minX * area.width, y: area.minY + b.minY * area.height,
                                        width: b.width * area.width, height: b.height * area.height))
        }
    }
}
