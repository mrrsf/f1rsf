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
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            request.recognitionLanguages = ["en-US"]
            request.minimumTextHeight = 0.014
            let handler = VNImageRequestHandler(cgImage: image, options: [:])
            do { try handler.perform([request]) } catch { return nil as BroadcastCue? }
            var lower = [String](), upper = [String]()
            for box in request.results ?? [] {
                guard let candidate = box.topCandidates(1).first, candidate.confidence > 0.65 else { continue }
                let rect = box.boundingBox
                if rect.midY < 0.37 && rect.minX > 0.22 && rect.midX < 0.92 { lower.append(candidate.string) }
                if rect.midY > 0.77 && rect.midX < 0.37 { upper.append(candidate.string) }
            }
            return BroadcastCue(lower: lower.joined(separator: " "), upper: upper.joined(separator: " "))
        }.value
    }
}
